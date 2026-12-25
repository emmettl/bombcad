import Foundation
import Testing
import simd

@testable import BlastModel

/// The live drag's component network against the CPU rules it was trained on
/// (`EnvelopeDamageAssessment.assess`, the SDOF and the damage levels), component by component.
///
/// The networks copy the CPU code; they are not judged against a run. So when the CPU's rules
/// change, the drag keeps the old answers until `scenebench response-data` is rerun and
/// `Scripts/ml/train_response.py` retrains it, and until now no test said so: the other live-response
/// suites check the inputs' layout, the weights' file and their training ranges, not the answers.
/// Here each wall, façade strip and roof of a small row of buildings, built five ways that between
/// them take every kind of wall and roof the networks read, is judged under its own predicted load
/// and under loads moved up to 0.8 of a decade in peak and impulse, as the training data's extra rows
/// were (`ResponseData.swift`). The CPU gives each its level; the component network, fed the same
/// row, gives its own. The shares that agree are pinned per kind of wall and roof just under what the
/// built-in weights give, so a rule change that moves a construction's levels fails here, naming it,
/// until the networks are retrained and the shares measured again.
///
/// Measured on Linux on 25 December 2026 (main at 540ce86b, built-in weights), over 300–1,200 rows a
/// group: the level exact for 98.9–100% of rows, within one level for 99.3–100%, and the network's
/// level below the CPU's on at most 0.34% (4 of 1,200). With the sheet pull-off measured from the
/// permanent set (cloud/blast-engine-review, 37ad473b), the sheeted roofs alone move, to 97.7% exact,
/// 98.8% within one and the network lower on 2.2% (13 of 600, from 2): the drag keeps roofs the CPU
/// now blows off. This suite then fails on them, as it should until the networks are retrained.
/// CPU only, about half a minute.
@Suite("Live response agrees with the CPU rules it copies")
struct LiveResponseAgreementTests {
    /// The five ways the row is built: every wall kind once, every roof kind at least once, the
    /// sheeted roof twice (its pull-off rule is the newest).
    static let builds: [(walls: EnvelopeConstruction.Kind, roof: EnvelopeConstruction.Kind)] = [
        (.reinforcedConcrete, .reinforcedConcrete), (.unreinforcedMasonry, .profiledSteelSheeting),
        (.reinforcedBlockwork, .crossLaminatedTimber), (.profiledSteelSheeting, .profiledSteelSheeting),
        (.crossLaminatedTimber, .reinforcedConcrete),
    ]

    /// The charges, kg, at the row's own place: the explorer's steps below 500 t.
    static let masses = [50.0, 500, 5_000]

    /// Each component's load moved by these powers of ten in peak and in impulse, every pair.
    static let moves = [-0.8, -0.4, 0, 0.4, 0.8]

    /// The least shares that must agree, for every group: the level exactly, and within one level.
    static let exactShare = 0.98
    static let withinOneShare = 0.99
    /// The most rows a group may have with the network's level below the CPU's: the unsafe side.
    static let lowerShare = 0.01

    struct Tally {
        var rows = 0
        var exact = 0
        var withinOne = 0
        /// Rows where the network's level is below the CPU's: it keeps what the CPU breaks.
        var networkLower = 0
    }

    /// Each group's tally ("roof profiledSteelSheeting", "wall reinforcedConcrete" and so on).
    static func tallies(weights: LiveResponse.Weights) throws -> [String: Tally] {
        let base = try FacadeGlassProbabilityTests.row()
        let uncertainty = FacadeLoadSurrogate.Uncertainty(yieldLogSD: 0.2, samples: 4)
        var tallies: [String: Tally] = [:]
        for build in builds {
            let scene = LiveResponse.WhatIf(walls: build.walls, roof: build.roof).applied(to: base)
            let prepared = FacadeLoadSurrogate.Prepared(scene: scene, cellSize: 2)
            for mass in masses {
                let (estimate, sides) = prepared.preview(charge: scene.charge.position, mass: mass)
                let batch = LiveResponse.batch(
                    estimate: estimate, sides: sides, mass: mass, cellSize: 2, coefficients: .adopted,
                    roofCoefficients: .roofs, uncertainty: uncertainty,
                    construction: { LiveResponse.constructionFeatures(scene.envelopeConstruction(for: $0)) },
                    glazing: { LiveResponse.glazingFeatures($0.mix) })
                #expect(batch.unknown == 0)
                let width = batch.componentWidth
                // Each building's top and base, as the training data takes them.
                let extent = Dictionary(grouping: estimate.loads.indices, by: { estimate.loads[$0].owner })
                    .mapValues { ks in
                        (
                            ks.map { Double(estimate.loads[$0].region.max.z) }.max()!,
                            ks.map { Double(estimate.loads[$0].region.min.z) }.min()!
                        )
                    }
                var rows: [Float] = []
                var cases: [(group: String, level: Int)] = []
                for k in estimate.components.indices
                where [.wall, .facade, .roof].contains(estimate.components[k].kind) {
                    let component = estimate.components[k]
                    let construction = scene.envelopeConstruction(for: component.owner)
                    let (top, bottom) = try #require(extent[component.owner])
                    let group = component.kind == .roof ? "roof \(build.roof)" : "wall \(build.walls)"
                    for peakMove in moves {
                        for impulseMove in moves {
                            var p = estimate.predictions[k]
                            p.peakPa *= pow(10, peakMove)
                            p.impulsePaS *= pow(10, impulseMove)
                            let load = FacadeLoadSurrogate.load(component, p, binS: 0.7e-3)
                            guard
                                let damage = EnvelopeDamageAssessment.assess(
                                    load, construction: construction, buildingTop: top, buildingBase: bottom),
                                !damage.material.isGlass
                            else { continue }
                            var row = Array(batch.components[(k * width)..<((k + 1) * width)])
                            row[0] = Float(log10(max(p.peakPa, 1e-6)))
                            row[1] = Float(log10(max(p.impulsePaS, 1e-6)))
                            rows += row
                            cases.append((group, damage.levels.upperBound.rawValue))
                        }
                    }
                }
                // The network's level: the largest of its five level outputs (its sixth is the glass).
                let out = weights.run("component", rows: rows, count: cases.count)
                for (r, item) in cases.enumerated() {
                    var best = 0
                    for c in 1..<5 where out[6 * r + c] > out[6 * r + best] { best = c }
                    var tally = tallies[item.group] ?? Tally()
                    tally.rows += 1
                    tally.exact += best == item.level ? 1 : 0
                    tally.withinOne += abs(best - item.level) <= 1 ? 1 : 0
                    tally.networkLower += best < item.level ? 1 : 0
                    tallies[item.group] = tally
                }
            }
        }
        return tallies
    }

    @Test("Every kind of wall and roof takes the CPU's level, under its own load and loads moved about it")
    func componentLevels() throws {
        let weights = try #require(LiveResponse.Weights.builtIn)
        let tallies = try Self.tallies(weights: weights)
        // Every wall kind and every roof kind the networks read is judged.
        #expect(tallies.keys.filter { $0.hasPrefix("wall") }.count == 5)
        #expect(tallies.keys.filter { $0.hasPrefix("roof") }.count == 3)
        for (group, tally) in tallies.sorted(by: { $0.key < $1.key }) {
            let exact = Double(tally.exact) / Double(tally.rows)
            let withinOne = Double(tally.withinOne) / Double(tally.rows)
            let words = String(
                format: "%@: %d rows, level exact %.4f, within one %.4f, the network lower on %d",
                group as NSString, tally.rows, exact, withinOne, tally.networkLower)
            #expect(tally.rows >= 100, "\(words)")
            #expect(
                exact >= Self.exactShare && withinOne >= Self.withinOneShare,
                "\(words). If the CPU's damage rules changed, rerun `scenebench response-data` and retrain (docs/learned-models.md)."
            )
            #expect(
                Double(tally.networkLower) / Double(tally.rows) <= Self.lowerShare,
                "\(words): the drag would keep what the CPU now breaks. Retrain (docs/learned-models.md).")
        }
    }
}
