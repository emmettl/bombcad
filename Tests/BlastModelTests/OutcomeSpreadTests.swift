import Foundation
import Testing
import simd

@testable import BlastModel

/// A spread of outcomes, shown (emmettl/bombcad-work#120): the quick estimate's own draws kept, and a
/// handful picked from milder to worse.
@Suite("A spread of outcomes: the estimate's draws, picked from milder to worse")
struct OutcomeSpreadTests {
    /// A row of blocks of flats, 20 × 10 m and 12 m high, east of a 100 kg charge at `distances` m,
    /// each glazed as flats are.
    static func row(_ distances: [Float] = [25, 45, 70, 100, 140, 190]) throws -> Scenario {
        var scene = Scenario(
            name: "Row", domainSize: SIMD3(500, 200, 60), boxes: [],
            charge: Charge(mass: 100, position: SIMD3(40, 100, 0)))
        var constructions: [EnvelopeConstruction] = []
        for (n, distance) in distances.enumerated() {
            let x = 40 + distance
            // Staggered north and south, so no block stands wholly in another's shadow.
            let y: Float = n % 2 == 0 ? 80 : 110
            let id = try scene.addEnvelopeObject(
                BuildingEnvelope(solids: [Box(min: SIMD3(x, y, 0), max: SIMD3(x + 20, y + 10, 12))]),
                name: "Block \(n)")
            var construction = EnvelopeConstruction.assumed(objectID: id)
            construction.glazing = .apartments
            construction.use = .residential
            constructions.append(construction)
        }
        scene.envelopeConstructions = constructions
        return scene
    }

    static let uncertainty = FacadeLoadSurrogate.Uncertainty(
        yieldLogSD: log(1.5) / 1.645, loadScatter: FacadeLoadSurrogate.Uncertainty.adoptedLoadScatter,
        samples: 40)

    static func look(_ scene: Scenario, spread: Int, preview: Bool = false)
        -> FacadeLoadSurrogate.Prepared.Look
    {
        FacadeLoadSurrogate.Prepared(scene: scene, cellSize: 2).look(
            charge: scene.charge.position, mass: Double(scene.charge.mass),
            constructions: { scene.envelopeConstruction(for: $0) }, uncertainty: uncertainty,
            preview: preview,
            spread: spread)
    }

    @Test("Keeping the draws leaves the chances as they were, and counted they give the chances")
    func draws() throws {
        let scene = try Self.row()
        let plain = Self.look(scene, spread: 0)
        let kept = Self.look(scene, spread: 5)
        #expect(plain.spread == nil)
        #expect(plain.glass == kept.glass)
        #expect(plain.structure == kept.structure)
        let spread = try #require(kept.spread)
        #expect(spread.draws == 40)
        // Every draw as an outcome: each side's blown-in count and each building's walls over the
        // draws are the chances.
        let all = (0..<spread.draws).map { spread.outcome(draw: $0, rank: 0) }
        for (s, side) in kept.glass.enumerated() {
            let blown = all.map { $0.sides[s].blownOut }.reduce(0, +) / Double(spread.draws)
            let some = all.map { $0.sides[s].someBroken }.reduce(0, +) / Double(spread.draws)
            #expect(abs(blown - side.blownOut) < 1e-9, "\(side)")
            #expect(abs(some - side.someBroken) < 1e-6, "\(side)")
        }
        for chance in kept.structure {
            let moderate =
                all.filter { Int($0.structure[chance.owner]!.walls) >= EnvelopeDamageLevel.moderate.rawValue }
                .count
            #expect(abs(Double(moderate) / Double(spread.draws) - chance.wallsModerate) < 1e-9, "\(chance)")
        }
        // Something breaks, and the draws do not all agree.
        #expect(kept.glass.contains { $0.someBroken > 0.5 })
        let severity = try #require(spread.severity[.glass])
        #expect(severity.max()! > severity.min()!)
    }

    @Test("Five picked at the 10th to 90th of 40 draws, mildest first, by each measure")
    func picked() throws {
        let scene = try Self.row()
        let spread = try #require(Self.look(scene, spread: 5).spread)
        for measure in [OutcomeSpread.Measure.glass, .walls, .thrown] {
            let shown = spread.outcomes(by: measure)
            #expect(shown.count == 5)
            #expect(shown.map(\.rank) == [0.1, 0.3, 0.5, 0.7, 0.9])
            #expect(Set(shown.map(\.draw)).count == 5)
            let severity = try #require(spread.severity[measure])
            let ordered = shown.map { severity[$0.draw] }
            #expect(ordered == ordered.sorted(), "\(measure): \(ordered)")
        }
        // By the glass, the worst shown breaks windows at least as far out as the mildest.
        let glass = spread.outcomes(by: .glass)
        #expect((glass.last!.reach.windowsBreakM ?? 0) >= (glass.first!.reach.windowsBreakM ?? 0))
        #expect(glass.last!.sidesBlownIn >= glass.first!.sidesBlownIn)
        // The same look, the same outcomes.
        let again = try #require(Self.look(scene, spread: 5).spread)
        #expect(again.outcomes(by: .glass) == glass)
    }

    @Test("Each outcome's yield is its draw's, and its colours are the explorer's codes")
    func yieldsAndCodes() throws {
        let scene = try Self.row()
        let look = Self.look(scene, spread: 5)
        let spread = try #require(look.spread)
        let masses = Self.uncertainty.masses(base: 100, draws: 40)
        #expect(zip(spread.chargeFactors, masses).allSatisfy { abs($0 * 100 - $1) < 1e-9 })
        #expect(spread.chargeFactors.max()! / spread.chargeFactors.min()! > 1.3)
        let outcome = spread.outcomes(by: .glass)[2]
        #expect(outcome.chargeFactor == spread.chargeFactors[outcome.draw])
        // Every glazed building coloured; walls on or off the scale's ends.
        #expect(Set(outcome.glassCodes.keys) == Set(look.glass.map(\.owner)))
        for (owner, code) in outcome.wallCodes {
            let damaged = Int(outcome.structure[owner]!.walls) >= EnvelopeDamageLevel.moderate.rawValue
            #expect(EnvelopeChanceColour.eighth(code: code, axis: 0, outward: -1) == (damaged ? 7 : 0))
        }
    }

    @Test("The words: how many were tried, how far the windows break either end, and why they differ")
    func words() throws {
        let scene = try Self.row()
        let spread = try #require(Self.look(scene, spread: 5).spread)
        let lines = spread.sentences(by: .glass)
        #expect(lines.count == 3)
        #expect(lines[0].hasPrefix("Five of the 40 ways it could go"))
        #expect(lines[1].contains("Windows break") || lines[1].contains("windows"))
        #expect(lines[2].contains("the charge's true size"))
        #expect(spread.sentences(by: .walls)[1].hasPrefix("Walls are damaged at"))
        #expect(OutcomeSpread.standing.contains("not of a real event"))
        // The reach line's cases.
        let near = ExplorerReach(windowsBreakM: 120, blownInM: 40, furthestM: 400)
        let far = ExplorerReach(windowsBreakM: 230, blownInM: 70, furthestM: 400)
        #expect(
            OutcomeSpread.reachLine(near, far)
                == "Windows break out to about 120 m from the charge in the mildest and 230 m in the worst.")
        let edge = ExplorerReach(windowsBreakM: 395, blownInM: 70, furthestM: 400)
        #expect(OutcomeSpread.reachLine(near, edge).contains("right to the edge of the scene"))
        #expect(
            OutcomeSpread.whyLine(factors: [1, 1, 1])
                == "What changes between them is what nobody knows beforehand: how strong each building's glass and walls are, and the estimate's own scatter."
        )
        #expect(OutcomeSpread.whyLine(factors: [0.8, 1, 1.3]).contains("here 0.8 to 1.3 times"))
    }

    @Test("None for a preview, none without draws, and none with fewer draws than asked")
    func none() throws {
        let scene = try Self.row([30, 60])
        #expect(Self.look(scene, spread: 5, preview: true).spread == nil)
        #expect(
            OutcomeSpread(
                sides: [], glassDraws: nil, structure: [], structureDraws: nil, uncertainty: Self.uncertainty,
                mass: 100) == nil)
        var few = Self.uncertainty
        few.samples = 3
        let look = FacadeLoadSurrogate.Prepared(scene: scene, cellSize: 2).look(
            charge: scene.charge.position, mass: 100, constructions: { scene.envelopeConstruction(for: $0) },
            uncertainty: few, spread: 5)
        #expect(look.spread == nil)
    }
}
