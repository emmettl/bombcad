import Foundation

/// A surface burst's blast carried far from the charge through air that is layered and moving:
/// the temperature and wind changing with height bend the weak shock up, into a shadow, or back
/// down to the ground, where it can break glass well beyond where still air would
/// (docs/long-range-blast.md).
///
/// The still-air blast at each range is Kingery–Bulmash's to 40 m/kg^(1/3) and a weak shock's
/// decay beyond (`stillAir`). What the layered air does to it is linear acoustics: a wide-angle
/// parabolic equation (Crank–Nicolson, as in Salomons, *Computational Atmospheric Acoustics*,
/// 2001) solved at each frequency over rigid flat ground, in the effective sound speed along the
/// bearing (the sound speed plus the wind's part along it), against the same equation in uniform
/// air. That ratio, frequency by frequency, is applied to the still-air wave's spectrum (a
/// Friedlander wave with the still-air peak, duration and impulse), and the wave so received is
/// read for its peak, positive impulse and arrival.
public enum LongRangeBlast {
    /// The ratio of specific heats of air.
    public static let gamma = 1.4

    /// The speed of sound in air at `temperature` kelvin (virtual temperature, if the air is
    /// moist).
    public static func soundSpeed(temperature: Double) -> Double {
        (gamma * CloudRise.gasConstant * temperature).squareRoot()
    }

    // MARK: - The air along one bearing

    /// The effective sound speed against height above the ground along one bearing: sampled
    /// every `spacing` metres from the ground, linear between samples and constant above the
    /// last.
    public struct Profile: Sendable, Equatable {
        public var spacing: Double
        /// In metres a second, from the ground up.
        public var speeds: [Double]

        public init(spacing: Double, speeds: [Double]) {
            precondition(spacing > 0 && speeds.count >= 2, "A profile needs two samples or more.")
            self.spacing = spacing
            self.speeds = speeds
        }

        /// From heights and speeds given at any levels, resampled every `spacing` metres to `top`.
        public init(heights: [Double], speeds: [Double], spacing: Double = 10, top: Double) {
            precondition(heights.count == speeds.count && heights.count >= 1)
            let count = Int((top / spacing).rounded(.up)) + 1
            let samples = (0..<max(count, 2)).map { index -> Double in
                let z = Double(index) * spacing
                guard let upper = heights.firstIndex(where: { $0 >= z }) else {
                    return speeds[speeds.count - 1]
                }
                guard upper > 0 else { return speeds[0] }
                let share = (z - heights[upper - 1]) / (heights[upper] - heights[upper - 1])
                return speeds[upper - 1] + share * (speeds[upper] - speeds[upper - 1])
            }
            self.init(spacing: spacing, speeds: samples)
        }

        /// Uniform air at `speed`.
        public static func uniform(_ speed: Double = 340.3) -> Profile {
            Profile(spacing: 1000, speeds: [speed, speed])
        }

        /// Still air whose sound speed changes linearly with height at `gradient` (s⁻¹), to `top`.
        public static func linear(ground: Double = 340.3, gradient: Double, spacing: Double = 10, top: Double)
            -> Profile
        {
            let count = Int((top / spacing).rounded(.up)) + 1
            return Profile(
                spacing: spacing, speeds: (0..<count).map { ground + gradient * Double($0) * spacing })
        }

        /// The standard atmosphere's lower layers (or any lapse rate) with a power-law wind,
        /// along `bearing` (radians anticlockwise from the scene's x axis, as `CloudWind`'s
        /// direction is).
        public init(
            atmosphere: CloudAtmosphere, wind: CloudWind? = nil, bearing: Double, spacing: Double = 10,
            top: Double = 20_000
        ) {
            let count = Int((top / spacing).rounded(.up)) + 1
            let along = SIMD2(cos(bearing), sin(bearing))
            let speeds = (0..<count).map { index -> Double in
                let z = Double(index) * spacing
                let c = LongRangeBlast.soundSpeed(temperature: atmosphere(z).temperature)
                guard let wind else { return c }
                let u = wind(z)
                return c + u.x * along.x + u.y * along.y
            }
            self.init(spacing: spacing, speeds: speeds)
        }

        /// A measured sounding, its temperature made virtual by its humidity, with its wind's part
        /// along `bearing` (radians anticlockwise from the scene's x axis; north is `north` radians
        /// from it, as `CloudSounding.wind` takes it). Above the sounding's top the air is held as
        /// at the top.
        public init(
            sounding: CloudSounding, bearing: Double, north: Double = .pi / 2, spacing: Double = 10,
            top: Double? = nil
        ) {
            let reach = sounding.levels[sounding.levels.count - 1].height - sounding.levels[0].height
            let top = top ?? reach
            let count = Int((top / spacing).rounded(.up)) + 1
            let along = SIMD2(cos(bearing), sin(bearing))
            let speeds = (0..<count).map { index -> Double in
                let z = min(Double(index) * spacing, reach)
                let virtual = sounding(z).temperature * (1 + 0.608 * sounding.humidity(z))
                let u = sounding.wind(z, north: north)
                return LongRangeBlast.soundSpeed(temperature: virtual) + u.x * along.x + u.y * along.y
            }
            self.init(spacing: spacing, speeds: speeds)
        }

        public var top: Double { spacing * Double(speeds.count - 1) }
        public var ground: Double { speeds[0] }

        public func callAsFunction(_ z: Double) -> Double {
            guard z > 0 else { return speeds[0] }
            let position = z / spacing
            let index = Int(position)
            guard index < speeds.count - 1 else { return speeds[speeds.count - 1] }
            let share = position - Double(index)
            return speeds[index] + share * (speeds[index + 1] - speeds[index])
        }
    }

    // MARK: - Still air

    /// The blast at a range in still, uniform air, incident, on the ground.
    public struct Still: Sendable, Equatable {
        /// Pa, Pa s, s, s.
        public var peak: Double
        public var impulse: Double
        public var duration: Double
        public var arrival: Double
    }

    /// The scaled distance beyond which the still air's blast is a weak shock's decay, not
    /// Kingery–Bulmash's (where its curves end).
    public static let weakShockStart = 40.0

    /// A surface burst of `mass` kg of TNT at `range` m in still air. Kingery–Bulmash's
    /// hemispherical surface burst to 40 m/kg^(1/3); beyond, a weak spherical shock: its peak
    /// falling as 1 / (R √ln(R/R₀)), its duration growing as √ln(R/R₀) and its impulse as 1/R
    /// (Whitham, *Linear and Nonlinear Waves*, 1974, §9.1; Landau and Lifshitz, *Fluid
    /// Mechanics*, §102), R₀ set so the peak's slope meets Kingery–Bulmash's at 40, and arriving
    /// at the speed of sound. Nil inside 0.2 m/kg^(1/3).
    public static func stillAir(mass: Double, range: Double, soundSpeed: Double = 340.3) -> Still? {
        let scale = cbrt(mass)
        let z = range / scale
        if z <= weakShockStart {
            guard let point = KingeryBulmash.point(at: z), let duration = KingeryBulmash.scaledDuration(at: z)
            else {
                return nil
            }
            return Still(
                peak: point.incidentPressure, impulse: point.scaledIncidentImpulse * scale,
                duration: duration * scale, arrival: point.scaledArrival * scale)
        }
        let edge = weakShockStart
        guard let point = KingeryBulmash.point(at: edge), let inner = KingeryBulmash.point(at: edge * 0.99),
            let duration = KingeryBulmash.scaledDuration(at: edge)
        else { return nil }
        let slope = log(point.incidentPressure / inner.incidentPressure) / log(1 / 0.99)
        // p ∝ 1/(R √L), L = ln(R/R₀): d ln p / d ln R = −1 − 1/(2L), so L at the edge is −1/(2(slope + 1)).
        let edgeLog = slope < -1.0001 ? -1 / (2 * (slope + 1)) : 5000
        let logRatio = edgeLog + log(z / edge)
        let spread = (logRatio / edgeLog).squareRoot()
        return Still(
            peak: point.incidentPressure * edge / z / spread,
            impulse: point.scaledIncidentImpulse * scale * edge / z,
            duration: duration * scale * spread,
            arrival: point.scaledArrival * scale + (range - edge * scale) / soundSpeed)
    }

    // MARK: - The parabolic equation

    /// How finely the parabolic equation is solved.
    public struct Grid: Sendable, Equatable {
        /// Points a wavelength in height, and wavelengths a range step.
        public var pointsPerWavelength = 10.0
        public var stepWavelengths = 0.5
        /// The height of the air that is solved, beneath the absorbing layer, in metres.
        public var height = 4000.0
        /// The absorbing layer above it, in wavelengths, and its strength (Salomons's A_t).
        public var absorbingWavelengths = 50.0
        public var absorbingStrength = 1.0
        /// The wide-angle (Padé (1,1)) equation, or the narrow-angle one.
        public var wideAngle = true

        public init() {}
    }

    /// A complex number, for the equation's field.
    public struct Complex: Sendable, Equatable {
        public var re: Double
        public var im: Double
        public init(_ re: Double, _ im: Double = 0) {
            self.re = re
            self.im = im
        }
        public static func + (a: Complex, b: Complex) -> Complex { Complex(a.re + b.re, a.im + b.im) }
        public static func - (a: Complex, b: Complex) -> Complex { Complex(a.re - b.re, a.im - b.im) }
        public static func * (a: Complex, b: Complex) -> Complex {
            Complex(a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re)
        }
        public static func * (a: Double, b: Complex) -> Complex { Complex(a * b.re, a * b.im) }
        public static func / (a: Complex, b: Complex) -> Complex {
            let d = b.re * b.re + b.im * b.im
            return Complex((a.re * b.re + a.im * b.im) / d, (a.im * b.re - a.re * b.im) / d)
        }
        public var magnitude: Double { (re * re + im * im).squareRoot() }
        public static func expi(_ phase: Double) -> Complex { Complex(cos(phase), sin(phase)) }
    }

    /// The field ψ at `receiverHeight` at each of `ranges` (ascending, metres), of a point source
    /// at `sourceHeight` over rigid ground, at `frequency` Hz, in air with `profile`'s effective
    /// sound speed; the pressure is ψ e^{ikr}/√r with k the ground's wavenumber (time as
    /// e^{−iωt}). `uniform` solves the same in air at the ground's speed everywhere.
    public static func field(
        profile: Profile, frequency: Double, sourceHeight: Double, receiverHeight: Double, ranges: [Double],
        grid: Grid = Grid(), uniform: Bool = false
    ) -> [Complex] {
        let c0 = profile.ground
        let k = 2 * Double.pi * frequency / c0
        let wavelength = c0 / frequency
        let dz = wavelength / grid.pointsPerWavelength
        let dr = wavelength * grid.stepWavelengths
        let physical = max(grid.height, 2 * max(sourceHeight, receiverHeight) + 4 * wavelength)
        let absorbing = grid.absorbingWavelengths * wavelength
        let count = Int(((physical + absorbing) / dz).rounded(.up))
        // n² − 1 at each node, with the absorbing layer's imaginary part.
        var coefficient = [Complex](repeating: Complex(0), count: count)
        for j in 0..<count {
            let z = Double(j) * dz
            let n = uniform ? 1 : c0 / profile(z)
            var value = Complex(n * n - 1)
            if z > physical {
                let depth = (z - physical) / absorbing
                value.im = grid.absorbingStrength * depth * depth
            }
            coefficient[j] = value
        }
        // The Gaussian starter with its image in the rigid ground (Salomons's wide-angle one).
        var psi = [Complex](repeating: Complex(0), count: count)
        let root = Complex(cos(Double.pi / 4), sin(Double.pi / 4)) * Complex(k.squareRoot())
        for j in 0..<count {
            let z = Double(j) * dz
            func bump(_ offset: Double) -> Double {
                let x2 = k * k * offset * offset
                return grid.wideAngle ? (1.3717 - 0.3701 * x2) * exp(-x2 / 3) : exp(-x2 / 2)
            }
            psi[j] = (bump(z - sourceHeight) + bump(z + sourceHeight)) * root
        }
        // (1 + a q) ψ_{n+1} = (1 + b q) ψ_n, q = ∂²/k²∂z² + (n² − 1); wide angle a = ¼ − ikΔr/4,
        // b = ¼ + ikΔr/4; narrow angle a = −ikΔr/2, b = +ikΔr/2.
        let quarter = grid.wideAngle ? 0.25 : 0
        let half = grid.wideAngle ? 0.25 : 0.5
        let a = Complex(quarter, -k * dr * half)
        let b = Complex(quarter, k * dr * half)
        let curvature = 1 / (k * k * dz * dz)
        // Rows: diagonal 1 + a(−2c + (n²−1)), off-diagonals a c (the ground row's upper one 2ac).
        var lower = [Complex](repeating: Complex(0), count: count)
        var diagonal = [Complex](repeating: Complex(0), count: count)
        var upper = [Complex](repeating: Complex(0), count: count)
        for j in 0..<count {
            diagonal[j] = Complex(1) + a * (Complex(-2 * curvature) + coefficient[j])
            lower[j] = a * Complex(curvature)
            upper[j] = a * Complex(j == 0 ? 2 * curvature : curvature)
        }
        // Thomas elimination's forward factors do not change from step to step.
        var factor = [Complex](repeating: Complex(0), count: count)
        var pivot = [Complex](repeating: Complex(0), count: count)
        pivot[0] = diagonal[0]
        for j in 1..<count {
            factor[j] = lower[j] / pivot[j - 1]
            pivot[j] = diagonal[j] - factor[j] * upper[j - 1]
        }
        let receiverIndex = receiverHeight / dz
        let below = min(Int(receiverIndex), count - 2)
        let share = receiverIndex - Double(below)
        func sample(_ values: [Complex]) -> Complex {
            (1 - share) * values[below] + share * values[below + 1]
        }
        var results = [Complex](repeating: Complex(0), count: ranges.count)
        var next = 0
        var r = 0.0
        var previous = sample(psi)
        var rhs = [Complex](repeating: Complex(0), count: count)
        let bCurvature = b * Complex(curvature)
        while next < ranges.count {
            // Right-hand side (1 + b q) ψ.
            for j in 0..<count {
                let below = j == 0 ? psi[1] : psi[j - 1]
                let above = j == count - 1 ? Complex(0) : psi[j + 1]
                let centre = psi[j]
                rhs[j] = centre + bCurvature * (below + above - 2 * centre) + b * coefficient[j] * centre
            }
            for j in 1..<count { rhs[j] = rhs[j] - factor[j] * rhs[j - 1] }
            psi[count - 1] = rhs[count - 1] / pivot[count - 1]
            for j in stride(from: count - 2, through: 0, by: -1) {
                psi[j] = (rhs[j] - upper[j] * psi[j + 1]) / pivot[j]
            }
            let current = sample(psi)
            let reached = r + dr
            while next < ranges.count && ranges[next] <= reached {
                let t = max(0, min(1, (ranges[next] - r) / dr))
                results[next] = (1 - t) * previous + t * current
                next += 1
            }
            previous = current
            r = reached
        }
        return results
    }

    // MARK: - The blast received

    /// The blast at one range along the bearing.
    public struct Point: Sendable, Equatable {
        public var range: Double
        public var still: Still
        /// Pa, Pa s and s, as received through the layered air.
        public var peak: Double
        public var impulse: Double
        public var arrival: Double
        /// The received over the still air's, of the peak and the positive impulse, each judged
        /// on the same band of frequencies.
        public var peakFactor: Double { peak / still.peak }
        public var impulseFactor: Double { impulse / still.impulse }
        /// The received wave and the still air's on the same band, each normalised by the band's
        /// still peak, sampled every `step` s from `start` s relative to the still arrival.
        public var wave: [Double] = []
        public var stillWave: [Double] = []
        public var start = 0.0
        public var step = 0.0
    }

    /// How the wave is put together from its frequencies.
    public struct Synthesis: Sendable, Equatable {
        /// The highest frequency, as a multiple of 1/duration at the nearest range, and a cap in Hz.
        public var bandwidth = 8.0
        public var highest = 20.0
        /// The time window, as a multiple of the farthest range's duration, and its least, s.
        public var window = 12.0
        public var shortestWindow = 6.0
        /// The share of the window before the still air's arrival.
        public var lead = 0.25

        public init() {}
    }

    /// The blast of a surface burst of `mass` kg of TNT at each of `ranges` (ascending, metres, at
    /// least 0.2 m/kg^(1/3)) along the bearing `profile` was made for, received at
    /// `receiverHeight`, the charge's centre at `sourceHeight`.
    public static func blast(
        mass: Double, profile: Profile, ranges: [Double], sourceHeight: Double = 2,
        receiverHeight: Double = 2,
        grid: Grid = Grid(), synthesis: Synthesis = Synthesis()
    ) -> [Point] {
        let still = ranges.map { stillAir(mass: mass, range: $0)! }
        guard let first = still.first, let last = still.last else { return [] }
        let shortest = still.map(\.duration).min() ?? first.duration
        // The window holds the wave and its tail, and arrivals as much earlier or later than the
        // still air's as the fastest and slowest air within the solved height allow.
        let solved = Int(min(grid.height, profile.top) / profile.spacing)
        let fastest = profile.speeds[0...solved].max() ?? profile.ground
        let slowest = profile.speeds[0...solved].min() ?? profile.ground
        let farthest = ranges[ranges.count - 1]
        let early = farthest * (1 / profile.ground - 1 / fastest) + 0.1 * last.duration
        let late = farthest * (1 / slowest - 1 / profile.ground)
        let window = max(synthesis.shortestWindow, synthesis.window * last.duration) + early + late
        let df = 1 / window
        let top = min(synthesis.highest, synthesis.bandwidth / shortest)
        let frequencies = (1...max(16, Int(top / df))).map { Double($0) * df }
        // The ratio of the layered air's field to the uniform air's, at every frequency and range.
        func transferRatio(frequency: Double) -> [Complex] {
            let layered = field(
                profile: profile, frequency: frequency, sourceHeight: sourceHeight,
                receiverHeight: receiverHeight,
                ranges: ranges, grid: grid)
            let uniform = field(
                profile: profile, frequency: frequency, sourceHeight: sourceHeight,
                receiverHeight: receiverHeight,
                ranges: ranges, grid: grid, uniform: true)
            return zip(layered, uniform).map { $0 / $1 }
        }
        var ratios = [[Complex]](repeating: [], count: frequencies.count)
        ratios.withUnsafeMutableBufferPointer { ratios in
            concurrently(iterations: frequencies.count) { index in
                ratios[index] = transferRatio(frequency: frequencies[index])
            }
        }
        return ranges.indices.map { index in
            let wave = still[index]
            let transfer = frequencies.indices.map { ratios[$0][index] }
            let received = receive(
                wave: wave, frequencies: frequencies, transfer: transfer, window: window,
                lead: early + synthesis.lead * (window - early - late))
            let reference = receive(
                wave: wave, frequencies: frequencies, transfer: transfer.map { _ in Complex(1) },
                window: window,
                lead: early + synthesis.lead * (window - early - late))
            return Point(
                range: ranges[index], still: wave, peak: wave.peak * received.peak / reference.peak,
                impulse: wave.impulse * received.impulse / reference.impulse,
                arrival: wave.arrival + received.arrival - reference.arrival,
                wave: received.pressures.map { $0 / reference.peak },
                stillWave: reference.pressures.map { $0 / reference.peak }, start: received.start,
                step: received.step)
        }
    }

    /// A Friedlander wave of `wave`'s peak, duration and impulse, through `transfer` at
    /// `frequencies`, with a Gaussian taper at the band's top and without its mean (which a
    /// periodic window cannot hold): its peak, largest positive impulse and arrival (where it
    /// first reaches half its peak), time from the still arrival, `lead` s before it.
    static func receive(
        wave: Still, frequencies: [Double], transfer: [Complex], window: Double, lead: Double
    ) -> (peak: Double, impulse: Double, arrival: Double, start: Double, step: Double, pressures: [Double]) {
        let duration = wave.duration
        // The decay that gives the Friedlander wave its impulse: I = P T (1/b − (1 − e^{−b})/b²).
        let target = wave.impulse / (wave.peak * duration)
        // The share falls from ½ at b → 0 as b grows: bisect on log b.
        var (low, high) = (1e-3, 50.0)
        for _ in 0..<80 {
            let middle = (low * high).squareRoot()
            let value = 1 / middle - (1 - exp(-middle)) / (middle * middle)
            if value > target { low = middle } else { high = middle }
        }
        let decay = (low * high).squareRoot()
        // A far-field wave carries no net impulse: its negative phase ends where the integral
        // returns to nothing (at 2T, an N wave, as b → 0); a wave whose Friedlander tail never
        // gets there (b > 1, close in) is left whole.
        func area(_ end: Double) -> Double {
            let rate = decay / duration
            return (1 - exp(-rate * end)) / rate
                - (1 / duration) * (1 / (rate * rate) - exp(-rate * end) * (end / rate + 1 / (rate * rate)))
        }
        var end = Double.infinity
        if area(50 * duration) < 0 {
            var (low, high) = (duration, 50 * duration)
            for _ in 0..<80 {
                let middle = 0.5 * (low + high)
                if area(middle) > 0 { low = middle } else { high = middle }
            }
            end = 0.5 * (low + high)
        }
        let top = frequencies[frequencies.count - 1]
        // F(ω) = P [1/α − 1/(T α²) − e^{−αc} ((1 − c/T)/α − 1/(T α²))], α = b/T − iω, for
        // p(τ) = P (1 − τ/T) e^{−bτ/T} up to c.
        let spectrum = zip(frequencies, transfer).map { frequency, h -> Complex in
            let omega = 2 * Double.pi * frequency
            let alpha = Complex(decay / duration, -omega)
            let one = Complex(1) / alpha
            var f = one - Complex(1 / duration) * one * one
            if end.isFinite {
                let cut = Complex(exp(-decay * end / duration)) * Complex.expi(omega * end)
                f = f - cut * (Complex(1 - end / duration) * one - Complex(1 / duration) * one * one)
            }
            let taper = exp(-pow(frequency / (0.5 * top), 2))
            return (taper * wave.peak) * h * f
        }
        let df = frequencies.count > 1 ? frequencies[1] - frequencies[0] : frequencies[0]
        let dt = 1 / (8 * top)
        let start = -lead
        let count = Int(window / dt)
        var peak = -Double.infinity
        var pressures = [Double](repeating: 0, count: count)
        for i in 0..<count {
            let t = start + Double(i) * dt
            var sum = 0.0
            for (k, f) in spectrum.enumerated() {
                let phase = -2 * Double.pi * frequencies[k] * t
                sum += f.re * cos(phase) - f.im * sin(phase)
            }
            let p = 2 * df * sum
            pressures[i] = p
            peak = max(peak, p)
        }
        var arrival = start
        if let index = pressures.firstIndex(where: { $0 >= 0.5 * peak }) {
            arrival = start + Double(index) * dt
        }
        var impulse = 0.0
        var lobe = 0.0
        for p in pressures {
            if p > 0 {
                lobe += p * dt
                impulse = max(impulse, lobe)
            } else {
                lobe = 0
            }
        }
        return (peak, impulse, arrival, start, dt, pressures)
    }
}
