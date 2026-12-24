import Foundation
import Testing

@testable import BlastModel

/// A sheet's pull on its screws measured from its permanent set (`EnvelopePanel.sheetPullOffFromSet`,
/// the default since 24 December 2026).
@Suite("Sheet pull-off from the permanent set")
struct SheetPullOffTests {
    let system = EnvelopePanel.profiledSheetOneWay(profile: .swedsteelSTW35, span: 1.8, continuous: true)

    func response(peak: Double, duration: Double) -> SDOFResponse {
        let bin = 1e-4
        let n = Int(duration / bin)
        let pulse = (0..<n).map { peak * (1 - (Double($0) + 0.5) / Double(n)) }
        return system.response(pressures: pulse, step: bin)
    }

    @Test("Elastic, the two measures agree")
    func elastic() {
        let r = response(peak: 0.3 * system.ultimateResistance, duration: 0.002)
        #expect(r.residualDeflection == 0)
        let a = EnvelopePanel.sheetPullOff(system, response: r, suction: 0, span: 1.8, fromSet: false)
        let b = EnvelopePanel.sheetPullOff(system, response: r, suction: 0, span: 1.8, fromSet: true)
        #expect(a > 0 && abs(a / b - 1) < 1e-12)
    }

    @Test("Set inward and springing back without passing its supports' plane, it still pulls on its screws")
    func yielded() {
        let r = response(peak: 4 * system.ultimateResistance, duration: 0.01)
        // Set inward, it springs back without passing its supports' plane.
        #expect(r.residualDeflection > 0 && r.reboundDeflection == 0 && (r.lowestAfterPeak ?? 0) > 0)
        let a = EnvelopePanel.sheetPullOff(system, response: r, suction: 0, span: 1.8, fromSet: false)
        let b = EnvelopePanel.sheetPullOff(system, response: r, suction: 0, span: 1.8, fromSet: true)
        #expect(a == 0)
        // Back from its set by the elastic rebound: the resistance it then pulls with, at most the
        // rebound's share of the ultimate.
        let outward = r.residualDeflection - r.lowestAfterPeak!
        let expected = 0.39 * min(system.stiffness * outward, system.ultimateResistance) * 1.8
        #expect(abs(b / expected - 1) < 1e-12 && b > 0)
    }

    @Test("Heavier loads never pull less once measured from the set")
    func monotonic() {
        var previous = 0.0
        for factor in stride(from: 1.0, through: 6.0, by: 0.25) {
            let r = response(peak: factor * system.ultimateResistance, duration: 0.005)
            let pull = EnvelopePanel.sheetPullOff(system, response: r, suction: 0, span: 1.8, fromSet: true)
            #expect(pull >= previous * 0.98)
            previous = max(previous, pull)
        }
    }

    @Test("Measured from the set by default; BOMBCAD_SHEET_PULLOFF_FROM_PLANE restores the plane")
    func byDefault() {
        let plane = ProcessInfo.processInfo.environment["BOMBCAD_SHEET_PULLOFF_FROM_PLANE"] != nil
        #expect(EnvelopePanel.sheetPullOffFromSet == !plane)
        let r = response(peak: 4 * system.ultimateResistance, duration: 0.01)
        let pull = EnvelopePanel.sheetPullOff(system, response: r, suction: 0, span: 1.8)
        #expect(plane ? pull == 0 : pull > 0)
    }
}
