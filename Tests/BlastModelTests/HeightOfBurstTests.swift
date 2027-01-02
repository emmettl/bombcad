import Foundation
import Testing
import simd

@testable import BlastModel

/// A raised charge in the quick estimate (`HeightOfBurst`, `FacadeLoadSurrogate.base`,
/// docs/height-of-burst.md).
@Suite("Height of burst")
struct HeightOfBurstTests {
    /// m for a scaled value in ft/lb^(1/3) and a charge of `mass` kg.
    static func metres(_ scaled: Double, mass: Double) -> Double {
        scaled * HeightOfBurst.metresPerFoot * cbrt(mass)
    }

    @Test("The tables give back the UFC's figure data")
    func tables() {
        // Figure 2-9's curve for 1.9 ft/lb^(1/3) at 0°, and Figure 2-13's for 1 at its end.
        #expect(abs(HeightOfBurst.reflectedPressure[3].at(0)! / 1_536.262 - 1) < 1e-5)
        #expect(abs(HeightOfBurst.triplePoint[0].at(9) / 10.01222 - 1) < 1e-5)
        // The free-air and surface curves at their shared point Z 100 ft/lb^(1/3).
        #expect(abs(HeightOfBurst.value(HeightOfBurst.freeAirPressure, 100) / 0.252106 - 1) < 1e-5)
        #expect(abs(HeightOfBurst.value(HeightOfBurst.surfacePressure, 100) / 0.346658 - 1) < 1e-5)
    }

    @Test("UFC 3-340-02 Example 2A-2: Hc/W^(1/3) 3.08 ft/lb^(1/3) at 73.3°")
    func example() {
        // The example reads 10.1 psi and 9.2 psi ms/lb^(1/3) off the printed figures; the data
        // give 10.9 and 9.6 there (log-linear between the 3.0 and 5.3 curves).
        let ground = HeightOfBurst.groundReflected(height: 3.08, angle: 73.3)
        #expect(abs(ground.pressure / 10.1 - 1) < 0.1)
        #expect(abs(ground.impulse / 9.2 - 1) < 0.06)
    }

    @Test("A charge at or near the ground is a surface burst, to the bit")
    func surface() {
        let mass = 100.0
        let low = HeightOfBurst.factors(
            chargeHeightM: 1, groundRangeM: 30, targetHeightM: 2, distanceM: 30, mass: mass)
        #expect(low == .surface)
        var f = FacadeLoadSurrogate.Features(
            distanceM: 30, cosIncidence: 0.8, buildingsCrossed: 0, blockedM: 0, ridgeM: 0, groundRiseM: 0,
            heightM: 2, shadowM: 0, frontM: 50)
        let before = FacadeLoadSurrogate.predict(f, mass: mass, cellSize: 1)
        f.chargeHeightM = 1
        f.planCosIncidence = 0.5
        let after = FacadeLoadSurrogate.predict(f, mass: mass, cellSize: 1)
        #expect(before.peakPa == after.peakPa && before.impulsePaS == after.impulsePaS)
    }

    @Test("Far out along the ground the Mach front is close to a surface burst")
    func farOut() {
        // 2 ft/lb^(1/3) up, 20 out (84°): Figure 2-9 reads within 10% of Figure 2-15 there.
        let mass = 1_000.0
        let f = HeightOfBurst.factors(
            chargeHeightM: Self.metres(2, mass: mass), groundRangeM: Self.metres(20, mass: mass),
            targetHeightM: 0, distanceM: Self.metres((400.0 + 4).squareRoot(), mass: mass), mass: mass)
        #expect(f.mach == 1)
        #expect(abs(f.peak - 1) < 0.1)
        #expect(abs(f.impulse - 1) < 0.15)
    }

    @Test("A charge raised to 5 ft/lb^(1/3) about doubles the ground's peak 12 out")
    func optimumHeight() {
        let mass = 10_000.0
        let height = Self.metres(5, mass: mass)
        // The Mach front forms about 5 out; Figure 2-9 over Figure 2-15 reads 2.1 in peak and 1.3
        // in impulse 12 out.
        let range = Self.metres(12, mass: mass)
        let f = HeightOfBurst.factors(
            chargeHeightM: height, groundRangeM: range, targetHeightM: 0,
            distanceM: (height * height + range * range).squareRoot(), mass: mass)
        #expect(f.mach == 1)
        #expect(f.peak > 1.9 && f.peak < 2.4)
        #expect(f.impulse > 1.2 && f.impulse < 1.5)
    }

    @Test("Before the Mach front forms, a wall's foot takes the ground's reflected pressure")
    func beforeTheMachFront() {
        // 2 m/kg^(1/3) up and 1 out (26.6°): the full air model read 1.69 of a surface burst's peak
        // at the ground and 0.58 of it 0.4 m/kg^(1/3) up (blastbench hob, 2 cm cells, 1 kg);
        // Rankine–Hugoniot's normal reflection of the free-air wave there gives 2.1.
        let mass = 1.0
        let foot = HeightOfBurst.factors(
            chargeHeightM: 2, groundRangeM: 1, targetHeightM: 0, distanceM: 5.0.squareRoot(), mass: mass)
        #expect(foot.mach == 1)
        #expect(foot.peak > 1.9 && foot.peak < 2.6)
        let up = HeightOfBurst.factors(
            chargeHeightM: 2, groundRangeM: 1, targetHeightM: 0.4, distanceM: (1 + 1.6 * 1.6).squareRoot(),
            mass: mass)
        #expect(up.mach == 0)
        #expect(up.peak > 0.6 && up.peak < 0.8)
    }

    @Test("Above the triple point the direct wave is a free-air burst's")
    func aboveTriplePoint() {
        let mass = 1_000.0
        // 5 ft/lb^(1/3) up and 8 out: the triple point is under 1 ft/lb^(1/3) up.
        let charge = Self.metres(5, mass: mass)
        let range = Self.metres(8, mass: mass)
        let triple = HeightOfBurst.triplePointHeight(charge: 5, ground: 8)
        #expect(triple > 0.2 && triple < 1)
        let target = Self.metres(3, mass: mass)
        let distance = (range * range + (charge - target) * (charge - target)).squareRoot()
        let f = HeightOfBurst.factors(
            chargeHeightM: charge, groundRangeM: range, targetHeightM: target, distanceM: distance, mass: mass
        )
        #expect(f.mach == 0)
        let z = distance / (HeightOfBurst.metresPerFoot * cbrt(mass))
        let free =
            HeightOfBurst.value(HeightOfBurst.freeAirPressure, z)
            / HeightOfBurst.value(HeightOfBurst.surfacePressure, z)
        #expect(abs(f.peak / free - 1) < 1e-9)
        #expect(f.peak < 0.8)
        // Its impulse and the image's below the ground, later and apart: what a surface burst adds
        // to a free-air burst's at the image's distance.
        let image = (range * range + (charge + target) * (charge + target)).squareRoot() / (distance / z)
        let impulse =
            (HeightOfBurst.value(HeightOfBurst.freeAirImpulse, z)
                + HeightOfBurst.value(HeightOfBurst.surfaceImpulse, image)
                - HeightOfBurst.value(HeightOfBurst.freeAirImpulse, image))
            / HeightOfBurst.value(HeightOfBurst.surfaceImpulse, z)
        #expect(abs(f.impulse / impulse - 1) < 1e-9)
    }

    @Test("The factors change without a jump as the charge rises and up a wall")
    func smooth() {
        let mass = 500.0
        let range = 40.0
        var last = HeightOfBurst.Factors.surface
        for step in 0...200 {
            let height = 0.5 + Double(step) * 0.1
            let f = HeightOfBurst.factors(
                chargeHeightM: height, groundRangeM: range, targetHeightM: 1.5,
                distanceM: (range * range + (height - 1.5) * (height - 1.5)).squareRoot(), mass: mass)
            #expect(abs(log(f.peak / last.peak)) < 0.08, "at \(height) m")
            last = f
        }
        let charge = 30.0
        last = HeightOfBurst.factors(
            chargeHeightM: charge, groundRangeM: range, targetHeightM: 0, distanceM: 50, mass: mass)
        for step in 1...120 {
            let target = Double(step) * 0.25
            let f = HeightOfBurst.factors(
                chargeHeightM: charge, groundRangeM: range, targetHeightM: target,
                distanceM: (range * range + (charge - target) * (charge - target)).squareRoot(), mass: mass)
            #expect(abs(log(f.peak / last.peak)) < 0.25, "at \(target) m up")
            last = f
        }
    }

    @Test("The quick estimate carries a raised charge: more on the ground floor past the charge's foot")
    func estimate() throws {
        // One 20 m cube 40 m (10 ft/lb^(1/3)) from a 1 t charge, raised from 1 m to 12 m
        // (3.0 ft/lb^(1/3)): the triple point is about 8 m up there.
        var scene = Scenario(
            name: "Raised", domainSize: SIMD3(300, 120, 80), boxes: [],
            charge: Charge(mass: 1_000, position: SIMD3(20, 60, 1)))
        try scene.addEnvelopeObject(
            BuildingEnvelope(solids: [Box(min: SIMD3(60, 50, 0), max: SIMD3(80, 70, 20))]))
        let low = FacadeLoadSurrogate.estimate(scene: scene, cellSize: 2)
        scene.charge.position.z = 12
        let high = FacadeLoadSurrogate.estimate(scene: scene, cellSize: 2)
        #expect(low.components.count == high.components.count)
        // The front's lowest strip: under the Mach front, level, and stronger than the surface burst's.
        let front = try #require(
            high.components.indices.filter {
                high.components[$0].kind == .facade && high.components[$0].axis == 0
                    && high.components[$0].outward < 0
            }.min { high.components[$0].region.min.z < high.components[$1].region.min.z })
        let air = FacadeLoadSurrogate.heightOfBurst(high.features[front], mass: 1_000)
        #expect(air.mach > 0.99)
        #expect(high.predictions[front].peakPa > 1.1 * low.predictions[front].peakPa)
        // The roof sees the Mach front side on, where the surface burst's reached it at a slant.
        let roof = try #require(high.components.indices.first { high.components[$0].kind == .roof })
        #expect(high.features[roof].planCosIncidence == 0)
        #expect(!air.outsideCharts)
    }
}
