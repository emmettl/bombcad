import Foundation
import Testing
import simd

@testable import BlastModel

/// Fixed reinforced concrete members whose supports yield before their middle
/// (`EnvelopePanel.fixedSupportsYield`), against Biggs (1964) and UFC 3-340-02's closed forms.
@Suite("Fixed supports that yield")
struct FixedSupportsYieldTests {
    let material = StructureMaterial.reinforcedConcrete

    func moment(steelArea: Double, depth: Double) -> Double {
        let force =
            steelArea * Double(material.steel!.yieldStress) * EnvelopePanel.reinforcementFlexureIncrease
        let block =
            force / (0.85 * Double(material.compressiveStrength) * EnvelopePanel.concreteFlexureIncrease)
        return force * (depth - block / 2)
    }

    @Test(
        "A fixed one-way strip yields at its supports at 12 M / L², then softens fivefold to 16 M / L², K_E 307 E I / L⁴"
    )
    func oneWay() {
        let span = 3.0
        let rigid = EnvelopePanel.reinforcedOneWay(
            thickness: 0.2, depth: 0.1, steelArea: 600e-6, material: material, span: span, edges: .fixed,
            supportsYield: false, fixity: nil)
        let yielding = EnvelopePanel.reinforcedOneWay(
            thickness: 0.2, depth: 0.1, steelArea: 600e-6, material: material, span: span, edges: .fixed,
            supportsYield: true, fixity: nil)
        let m = moment(steelArea: 600e-6, depth: 0.1)
        #expect(yielding.backbone.count == 2)
        #expect(abs(yielding.backbone[0].y / (12 * m / (span * span)) - 1) < 1e-12)
        #expect(abs(yielding.ultimateResistance / rigid.ultimateResistance - 1) < 1e-12)
        #expect(abs(yielding.stiffness / rigid.stiffness - 1) < 1e-12)
        let second =
            (yielding.backbone[1].y - yielding.backbone[0].y)
            / (yielding.backbone[1].x - yielding.backbone[0].x)
        #expect(abs(second / rigid.stiffness - 0.2) < 1e-12)
        // UFC's K_E for a fixed member under a uniform load: 307 E I / L⁴ against the clamped 384.
        let equivalent = yielding.ultimateResistance / yielding.equivalentElasticDeflection
        #expect(abs(equivalent / rigid.stiffness - 307.0 / 384) < 1e-3)
        // The rigid strip's X_E is its single line's.
        #expect(abs(rigid.equivalentElasticDeflection / rigid.backbone[0].x - 1) < 1e-12)
        // Simply supported strips are unchanged.
        let simple = EnvelopePanel.reinforcedOneWay(
            thickness: 0.2, depth: 0.1, steelArea: 600e-6, material: material, span: span, supportsYield: true
        )
        #expect(simple.backbone.count == 1)
    }

    @Test(
        "A fixed two-way panel is clamped until a long edge yields, then simply supported up to the yield line"
    )
    func twoWay() {
        for (a, b) in [(4.0, 4.0), (3.0, 4.5), (3.0, 6.0)] {
            let rigid = EnvelopePanel.reinforcedConcrete(
                thickness: 0.2, depth: 0.15, steelArea: 800e-6, material: material, a: a, b: b,
                supportsYield: false, fixity: nil)
            let yielding = EnvelopePanel.reinforcedConcrete(
                thickness: 0.2, depth: 0.15, steelArea: 800e-6, material: material, a: a, b: b,
                supportsYield: true, fixity: nil)
            let simple = EnvelopePanel.reinforcedConcrete(
                thickness: 0.2, depth: 0.15, steelArea: 800e-6, material: material, a: a, b: b,
                edges: .simplySupported, supportsYield: true, fixity: nil)
            let m = moment(steelArea: 800e-6, depth: 0.15)
            #expect(yielding.backbone.count == 2)
            #expect(abs(yielding.stiffness / rigid.stiffness - 1) < 1e-12)
            #expect(
                abs(yielding.backbone[0].y / EnvelopePanel.pressureAtMoment(m, a: a, b: b, edges: .fixed) - 1)
                    < 1e-12)
            #expect(abs(yielding.ultimateResistance / rigid.ultimateResistance - 1) < 1e-12)
            let second =
                (yielding.backbone[1].y - yielding.backbone[0].y)
                / (yielding.backbone[1].x - yielding.backbone[0].x)
            #expect(abs(second / simple.stiffness - 1) < 1e-9)
            // Softer than the clamped line, stiffer than the simply supported one.
            let equivalent = yielding.ultimateResistance / yielding.equivalentElasticDeflection
            #expect(equivalent < rigid.stiffness && equivalent > simple.stiffness)
            #expect(yielding.period > rigid.period)
        }
        // A square panel: the clamped line is about 1.8 times UFC's equivalent stiffness.
        let rigid = EnvelopePanel.reinforcedConcrete(
            thickness: 0.2, depth: 0.15, steelArea: 800e-6, material: material, a: 4, b: 4,
            supportsYield: false, fixity: nil)
        let yielding = EnvelopePanel.reinforcedConcrete(
            thickness: 0.2, depth: 0.15, steelArea: 800e-6, material: material, a: 4, b: 4,
            supportsYield: true, fixity: nil)
        let ratio = rigid.stiffness / (yielding.ultimateResistance / yielding.equivalentElasticDeflection)
        #expect(ratio > 1.7 && ratio < 1.9)
    }

    @Test("Off by default, so no result moves unless it is asked for")
    func offByDefault() {
        #expect(
            EnvelopePanel.fixedSupportsYield
                == (ProcessInfo.processInfo.environment["BOMBCAD_FIXED_SUPPORTS_YIELD"] != nil))
        let strip = EnvelopePanel.reinforcedOneWay(
            thickness: 0.2, depth: 0.1, steelArea: 600e-6, material: material, span: 3, edges: .fixed)
        let panel = EnvelopePanel.reinforcedConcrete(
            thickness: 0.2, depth: 0.15, steelArea: 800e-6, material: material, a: 4, b: 4)
        #expect(
            (EnvelopePanel.edgeFixity == nil)
                == (ProcessInfo.processInfo.environment["BOMBCAD_EDGE_FIXITY"] == nil))
        if !EnvelopePanel.fixedSupportsYield, EnvelopePanel.edgeFixity == nil {
            #expect(strip.backbone.count == 1 && panel.backbone.count == 1)
        }
    }

    @Test(
        "Under the same impulse the yielding strip deflects further, and less than the simply supported one")
    func impulse() {
        func strip(_ edges: EnvelopePanel.Edges, _ yields: Bool) -> SDOFSystem {
            EnvelopePanel.reinforcedOneWay(
                thickness: 0.2, depth: 0.1, steelArea: 600e-6, material: material, span: 3, edges: edges,
                supportsYield: yields, fixity: nil)
        }
        let width = 1e-4
        for impulse in [300.0, 1_000, 3_000] {  // Pa s, elastic to well past yield
            let peaks = [strip(.fixed, false), strip(.fixed, true), strip(.simplySupported, false)].map {
                $0.response(pressures: [impulse / width], step: width).peakDeflection
            }
            #expect(peaks[0] < peaks[1] && peaks[1] < peaks[2])
        }
    }

    @Test(
        "Edges held part of the way: clamped at fixity 1, simply supported at 0, compliances weighed between")
    func fixity() {
        func panel(_ fixity: Double?, yields: Bool = false, edges: EnvelopePanel.Edges = .fixed) -> SDOFSystem
        {
            EnvelopePanel.reinforcedConcrete(
                thickness: 0.2, depth: 0.15, steelArea: 800e-6, material: material, a: 4, b: 6, edges: edges,
                supportsYield: yields, fixity: fixity)
        }
        let yielding = panel(nil, yields: true)
        let whole = panel(1)
        #expect(whole.backbone.count == 2)
        for (a, b) in zip(whole.backbone, yielding.backbone) {
            #expect(simd_length(a - b) < 1e-9 * simd_length(b))
        }
        let clamped = panel(nil)
        let simple = panel(nil, edges: .simplySupported)
        let free = panel(0)
        #expect(free.backbone.count == 1)
        #expect(abs(free.stiffness / simple.stiffness - 1) < 1e-12)
        #expect(abs(free.ultimateResistance / clamped.ultimateResistance - 1) < 1e-12)
        let half = panel(0.5)
        #expect(
            abs(1 / half.stiffness - (0.5 / clamped.stiffness + 0.5 / simple.stiffness)) < 1e-12
                / half.stiffness)
        // Its edges yield at twice the clamped plate's pressure, then it softens to the simply supported plate.
        #expect(abs(half.backbone[0].y / (2 * yielding.backbone[0].y) - 1) < 1e-12)
        let second = (half.backbone[1].y - half.backbone[0].y) / (half.backbone[1].x - half.backbone[0].x)
        #expect(abs(second / simple.stiffness - 1) < 1e-9)
        // The one-way strip the same way.
        let strip = EnvelopePanel.reinforcedOneWay(
            thickness: 0.2, depth: 0.1, steelArea: 600e-6, material: material, span: 3, edges: .fixed,
            supportsYield: false, fixity: 0.5)
        let rigid = EnvelopePanel.reinforcedOneWay(
            thickness: 0.2, depth: 0.1, steelArea: 600e-6, material: material, span: 3, edges: .fixed,
            supportsYield: false, fixity: nil)
        #expect(abs(strip.stiffness / rigid.stiffness - 1 / (0.5 + 0.5 * 5)) < 1e-12)
    }
}
