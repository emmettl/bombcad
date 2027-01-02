import Foundation

/// A raised charge's blast at a point near the ground, against a surface burst's, by UFC 3-340-02
/// (2008, with Change 2) §2-13.2 and Figures 2-7, 2-9, 2-10, 2-13 and 2-15, taken from the UFC's
/// own figure data (`Scripts/height-of-burst/tabulate.py`, `HeightOfBurstCurves.swift`).
///
/// The UFC's method: the initial wave reflects off the ground and, past a distance that grows with
/// the height of the charge, the two merge into a Mach front that runs out along the ground as a
/// plane wave, uniform up to the triple point (Figure 2-13). Below the triple point the Mach front's
/// incident peak and impulse are the ground's reflected pressure and impulse for the charge's
/// scaled height and the angle of incidence (Figures 2-9 and 2-10). Nearer the charge than where
/// the Mach front forms, the same figures give the ground's own reflected pressure and impulse, and
/// a point at the ground takes them too: the wave off the ground meets the direct wave there (the
/// full air model's runs of 2 January 2027 showed it, docs/height-of-burst.md). Above the triple
/// point, or that far above the ground, a point sees the direct wave of a free-air burst (Figure
/// 2-7) and, later and apart, the wave off the ground (Figure 2-12b), taken here as from the
/// charge's image under the ground: its impulse is added (as much as a surface burst's exceeds a
/// free-air burst's there), its peak not.
///
/// `factors` gives those incident values over the hemispherical surface burst's (Figure 2-15) at
/// the same distance, so that the quick estimate, whose base and fitted terms are a surface burst's
/// (`FacadeLoadSurrogate.base`), carries them as a correction (docs/height-of-burst.md).
public enum HeightOfBurst {
    /// One curve of Figure 2-9 or 2-10: its scaled charge height, ft/lb^(1/3), its last angle of
    /// incidence, degrees, and its values at angles evenly spaced from 0° to that end.
    struct Angles: Sendable {
        let height: Double
        let end: Double
        let values: [Double]

        /// The curve at `angle`, log-linear between its points; past its end, nil.
        func at(_ angle: Double) -> Double? {
            guard angle <= end else { return nil }
            let x = max(angle, 0) / end * Double(values.count - 1)
            let i = min(Int(x), values.count - 2)
            let f = x - Double(i)
            return exp(log(values[i]) + f * (log(values[i + 1]) - log(values[i])))
        }
    }

    /// One curve of Figure 2-13: its scaled charge height, ft/lb^(1/3), and the triple point's scaled
    /// height, ft/lb^(1/3), at scaled horizontal distances evenly spaced from `from` to `to`.
    struct Path: Sendable {
        let height: Double
        let from: Double
        let to: Double
        let values: [Double]

        /// Where the Mach front forms, ft/lb^(1/3): the curve's first fifth carried straight back to
        /// the ground, but no nearer the charge than 38° from under it, the least angle any other
        /// curve gives this way (the curve for 7 ft/lb^(1/3) starts almost level, and carried back
        /// would put it at 16°).
        var formation: Double {
            let k = values.count / 5
            let step = (to - from) / Double(values.count - 1)
            let slope = (values[k] - values[0]) / (Double(k) * step)
            let back = slope > 0 ? from - values[0] / slope : -Double.infinity
            return min(max(back, height * tan(38 * Double.pi / 180)), from)
        }

        /// The triple point's height at `distance`: linear between the points and carried on
        /// straight from the last stretch past the curve's end; before its start, straight down
        /// to the ground at `formation`, and nothing nearer.
        func at(_ distance: Double) -> Double {
            if distance < from {
                let start = formation
                guard distance > start, from > start else { return 0 }
                return values[0] * (distance - start) / (from - start)
            }
            let step = (to - from) / Double(values.count - 1)
            let x = (distance - from) / step
            let i = min(Int(x.rounded(.down)), values.count - 2)
            let f = x - Double(i)
            return max(values[i] + f * (values[i + 1] - values[i]), 0)
        }
    }

    /// m/kg^(1/3) in one ft/lb^(1/3).
    public static let metresPerFoot = 0.3048 / cbrt(0.453_592_37)

    /// At or below this scaled height of the charge's centre above the ground, ft/lb^(1/3)
    /// (0.40 m/kg^(1/3)), a surface burst: the lowest charge height Figure 2-13 draws, where the
    /// Mach front forms at once and the ground's loads are within about 25% of a surface burst's
    /// beyond a scaled ground distance of 3 ft/lb^(1/3) (docs/height-of-burst.md). Every charge the
    /// surrogates were fitted on stood below it.
    public static let surfaceBurstBelow = 1.0
    /// The correction is taken in full from this scaled height, ft/lb^(1/3) (0.79 m/kg^(1/3)); from
    /// `surfaceBurstBelow` to here it grows evenly in the log of the height, so that raising a
    /// charge changes the loads smoothly.
    public static let fullFrom = 2.0
    /// The highest charge Figures 2-9 and 2-10 draw, ft/lb^(1/3) (5.67 m/kg^(1/3)): above it the
    /// values are held at its curve and marked outside the charts.
    public static let highestCharge = 14.3
    /// The highest charge Figure 2-13 draws, ft/lb^(1/3) (2.78 m/kg^(1/3)): above it the triple
    /// point's path is its curve scaled up with the height, and marked outside the charts.
    public static let highestTriplePoint = 7.0
    /// The share of the triple point's height above it over which a point goes from the ground's
    /// values to the direct wave's, so that the loads change smoothly up a wall.
    public static let tripleBand = 0.3
    /// That band's least height, ft/lb^(1/3) (0.2 m/kg^(1/3)): before the Mach front forms, the
    /// height over which the ground's reflected values at a wall's foot give way to the direct
    /// wave's, as the wave off the ground falls behind the direct one. The air model's runs of
    /// 2 January 2027 read the merged wave at the ground and the direct wave 0.4 m/kg^(1/3) up.
    public static let leastBand = 0.5

    /// A raised charge's incident values at a point over a surface burst's at the same distance.
    public struct Factors: Sendable, Equatable {
        /// The incident peak pressure's factor.
        public var peak: Double
        /// The incident impulse's factor.
        public var impulse: Double
        /// How much of the load is the ground's, the Mach front running along it or, before that
        /// forms, the direct wave and the wave off the ground together, rather than the direct
        /// wave's alone: 0 to 1.
        public var mach: Double
        /// Whether the charge stands higher than the charts draw (`highestTriplePoint`), so that
        /// the values are carried beyond them.
        public var outsideCharts: Bool

        /// A surface burst's: nothing changes.
        public static let surface = Factors(peak: 1, impulse: 1, mach: 0, outsideCharts: false)
    }

    /// The factors at a point `targetHeightM` above the ground and `groundRangeM` from the point
    /// under a charge of `mass` kg of TNT whose centre is `chargeHeightM` above the ground,
    /// `distanceM` from the point in a straight line; `.surface` for a charge at or below
    /// `surfaceBurstBelow`.
    public static func factors(
        chargeHeightM: Double, groundRangeM: Double, targetHeightM: Double, distanceM: Double, mass: Double
    ) -> Factors {
        guard mass > 0, mass.isFinite, chargeHeightM.isFinite, groundRangeM.isFinite else { return .surface }
        let root = cbrt(mass) * metresPerFoot
        let h = chargeHeightM / root
        guard h > surfaceBurstBelow else { return .surface }
        let weight = min(log(h / surfaceBurstBelow) / log(fullFrom / surfaceBurstBelow), 1)
        let ground = max(groundRangeM, 0) / root
        let target = max(targetHeightM, 0) / root
        let distance = max(distanceM / root, 1e-3)
        // The direct wave: a free-air burst's over a surface burst's at the same distance. The wave
        // off the ground comes apart and later, as from the charge's image under the ground: it adds
        // its impulse but not its peak. That impulse is what a surface burst adds to a free-air
        // burst's at the image's distance, so that a charge lowered to the ground gives the surface
        // burst's impulse again.
        let image = (ground * ground + (h + target) * (h + target)).squareRoot()
        let freePeak = value(freeAirPressure, distance) / value(surfacePressure, distance)
        let freeImpulse =
            (value(freeAirImpulse, distance) + value(surfaceImpulse, image) - value(freeAirImpulse, image))
            / value(surfaceImpulse, distance)
        // The Mach front: the ground's reflected values at this angle, over the surface burst's at
        // the ground point's own distance, then carried to this point's distance.
        let angle = atan2(ground, h) * 180 / .pi
        let groundDistance = (ground * ground + h * h).squareRoot()
        let machPeak =
            ratio(reflectedPressure, surfacePressure, height: h, angle: angle)
            * value(surfacePressure, groundDistance) / value(surfacePressure, distance)
        let machImpulse =
            ratio(reflectedImpulse, surfaceImpulse, height: h, angle: angle)
            * value(surfaceImpulse, groundDistance) / value(surfaceImpulse, distance)
        let triple = triplePointHeight(charge: h, ground: ground)
        // The ground's values up to the triple point (or at the ground itself before the Mach front
        // forms), giving way to the direct wave's over a band above it.
        let band = max(tripleBand * triple, leastBand)
        let mach = min(max((triple + band - target) / band, 0), 1)
        let peak = exp(weight * (mach * log(machPeak) + (1 - mach) * log(freePeak)))
        let impulse = exp(weight * (mach * log(machImpulse) + (1 - mach) * log(freeImpulse)))
        return Factors(
            peak: peak, impulse: impulse, mach: weight * mach, outsideCharts: h > highestTriplePoint)
    }

    /// The triple point's scaled height, ft/lb^(1/3), `ground` ft/lb^(1/3) out from under a charge
    /// `charge` ft/lb^(1/3) up (Figure 2-13): between its curves linear in the charge's height;
    /// above the highest, that curve scaled with the height.
    public static func triplePointHeight(charge: Double, ground: Double) -> Double {
        let paths = triplePoint
        if charge >= highestTriplePoint {
            let top = paths[paths.count - 1]
            let s = charge / top.height
            return s * top.at(ground / s)
        }
        let c = max(charge, paths[0].height)
        let i = min(paths.lastIndex { $0.height <= c } ?? 0, paths.count - 2)
        let f = (c - paths[i].height) / (paths[i + 1].height - paths[i].height)
        return (1 - f) * paths[i].at(ground) + f * paths[i + 1].at(ground)
    }

    /// Figure 2-9's peak reflected pressure, psi, and Figure 2-10's scaled reflected impulse, psi
    /// ms/lb^(1/3), on the ground for a charge `height` ft/lb^(1/3) up at `angle` degrees, as
    /// `factors` reads them.
    public static func groundReflected(height: Double, angle: Double) -> (pressure: Double, impulse: Double) {
        let distance = height / cos(min(max(angle, 0), 89) * .pi / 180)
        return (
            ratio(reflectedPressure, surfacePressure, height: height, angle: angle)
                * value(surfacePressure, distance),
            ratio(reflectedImpulse, surfaceImpulse, height: height, angle: angle)
                * value(surfaceImpulse, distance)
        )
    }

    /// Figure 2-9's or 2-10's value for a charge `height` ft/lb^(1/3) up at `angle` degrees over the
    /// surface burst's `surface` at the ground point's distance: each curve's ratio held past its
    /// last angle, and the ratio log-linear in the charge's height between the curves (held at the
    /// highest and lowest).
    static func ratio(_ curves: [Angles], _ surface: [SIMD2<Double>], height: Double, angle: Double) -> Double
    {
        func curveRatio(_ curve: Angles) -> Double {
            let a = min(max(angle, 0), curve.end)
            let distance = curve.height / cos(a * .pi / 180)
            return curve.at(a)! / value(surface, distance)
        }
        let h = min(max(height, curves[0].height), curves[curves.count - 1].height)
        let i = min(curves.lastIndex { $0.height <= h } ?? 0, curves.count - 2)
        let f = log(h / curves[i].height) / log(curves[i + 1].height / curves[i].height)
        return exp((1 - f) * log(curveRatio(curves[i])) + f * log(curveRatio(curves[i + 1])))
    }

    /// A curve of (Z, value) at `z`, log–log between its points and carried on in the log from
    /// its first or last stretch outside them.
    static func value(_ curve: [SIMD2<Double>], _ z: Double) -> Double {
        var lo = 0
        var hi = curve.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if curve[mid].x <= z { lo = mid } else { hi = mid }
        }
        let a = curve[lo]
        let b = curve[hi]
        let f = log(z / a.x) / log(b.x / a.x)
        return exp(log(a.y) + f * (log(b.y) - log(a.y)))
    }
}
