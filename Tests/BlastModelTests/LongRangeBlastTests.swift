import Foundation
import Testing

@testable import BlastModel

@Suite("A blast carried far through layered, moving air", .timeLimit(.minutes(20)))
struct LongRangeBlastTests {
    /// Beyond Kingery–Bulmash's last scaled distance the weak shock carries on from it without a
    /// step, its peak falling a little faster than 1/R and its impulse as 1/R.
    @Test func stillAirCarriesOnPastKingeryBulmash() throws {
        let mass = 1e6
        let edge = LongRangeBlast.weakShockStart * cbrt(mass)
        let inside = try #require(LongRangeBlast.stillAir(mass: mass, range: edge * 0.999))
        let outside = try #require(LongRangeBlast.stillAir(mass: mass, range: edge * 1.001))
        #expect(abs(outside.peak / inside.peak - 1) < 0.01)
        #expect(abs(outside.impulse / inside.impulse - 1) < 0.01)
        #expect(abs(outside.duration / inside.duration - 1) < 0.01)
        let far = try #require(LongRangeBlast.stillAir(mass: mass, range: edge * 4))
        let slope = log(far.peak / outside.peak) / log(4 / 1.001)
        #expect(slope < -1 && slope > -1.4)
        #expect(abs(far.impulse * 4 / outside.impulse - 1.001) < 0.01)
        #expect(far.duration > outside.duration)
    }

    /// In uniform air over rigid ground the equation gives the exact direct and reflected waves,
    /// e^{ikR₁}/R₁ + e^{ikR₂}/R₂, to within half a decibel, interference and all.
    @Test func uniformAirMatchesTheTwoWaves() {
        let frequency = 10.0
        let (source, receiver) = (30.0, 30.0)
        let ranges = [500.0, 1000, 2000, 4000]
        var grid = LongRangeBlast.Grid()
        grid.height = 300
        let psi = LongRangeBlast.field(
            profile: .uniform(), frequency: frequency, sourceHeight: source, receiverHeight: receiver,
            ranges: ranges, grid: grid, uniform: true)
        let k = 2 * Double.pi * frequency / LongRangeBlast.Profile.uniform().ground
        for (range, value) in zip(ranges, psi) {
            let (r1, r2) = (hypot(range, receiver - source), hypot(range, receiver + source))
            let exact =
                LongRangeBlast.Complex.expi(k * r1) * LongRangeBlast.Complex(1 / r1)
                + LongRangeBlast.Complex.expi(k * r2) * LongRangeBlast.Complex(1 / r2)
            let solved =
                value * LongRangeBlast.Complex.expi(k * range)
                * LongRangeBlast.Complex(1 / range.squareRoot())
            #expect(abs(20 * log10(solved.magnitude / exact.magnitude)) < 0.5, "at \(range) m")
        }
    }

    /// The same air, layered or not, along the bearing the profile was made for: uniform air
    /// leaves the still blast as it was.
    @Test func uniformAirLeavesTheBlastAlone() {
        let points = LongRangeBlast.blast(mass: 1e6, profile: .uniform(), ranges: [5000, 20_000])
        for point in points {
            #expect(abs(point.peakFactor - 1) < 1e-9)
            #expect(abs(point.impulseFactor - 1) < 1e-9)
            #expect(abs(point.arrival - point.still.arrival) < 1e-9)
        }
    }

    /// Against Scripts/reference/long_range.py's own Crank–Nicolson solution (`pe_field`) at 2 Hz
    /// in a surface inversion (sound speed up 10 m/s over 300 m, falling 4 m/s a km above):
    /// |layered / uniform| 2.7386, 3.9433 and 5.5427 at 5, 10 and 20 km, phases −1.9612, 1.5140
    /// and 2.2448 rad.
    @Test func matchesThePythonReferenceInAnInversion() {
        let top = 20_000.0
        let profile = LongRangeBlast.Profile(
            heights: [0, 300, top], speeds: [340.3, 350.3, 350.3 - 0.004 * (top - 300)], top: top)
        let ranges = [5000.0, 10_000, 20_000]
        let layered = LongRangeBlast.field(
            profile: profile, frequency: 2, sourceHeight: 2, receiverHeight: 2, ranges: ranges)
        let uniform = LongRangeBlast.field(
            profile: profile, frequency: 2, sourceHeight: 2, receiverHeight: 2, ranges: ranges, uniform: true)
        let expected = [(2.7386, -1.9612), (3.9433, 1.5140), (5.5427, 2.2448)]
        for (index, (magnitude, phase)) in expected.enumerated() {
            let ratio = layered[index] / uniform[index]
            #expect(abs(ratio.magnitude / magnitude - 1) < 1e-3, "at \(ranges[index]) m")
            #expect(abs(atan2(ratio.im, ratio.re) - phase) < 1e-3, "at \(ranges[index]) m")
        }
    }

    /// In still air whose sound speed rises 5 m/s a km, the first ray to come back down reaches
    /// 40 km 1.63 s before a straight path would (its closed form: each hop a circular arc,
    /// 2 atanh(sin θ)/g long, θ = atan(g x / 2c₀)), and the blast there comes in with it; downward
    /// refraction raises the peak.
    @Test func downwardRefractionArrivesWithTheRays() throws {
        let gradient = 0.005
        let range = 40_000.0
        let c0 = 340.3
        let theta = atan(gradient * range / (2 * c0))
        let ray = 2 * atanh(sin(theta)) / gradient - range / c0
        let point = try #require(
            LongRangeBlast.blast(
                mass: 1e5, profile: .linear(gradient: gradient, top: 20_000), ranges: [range]
            ).first)
        #expect(abs((point.arrival - point.still.arrival) - ray) < 0.1)
        #expect(point.peakFactor > 1.5)
    }

    /// Downwind the wind bends the blast down and raises it; upwind it lifts it off the ground.
    @Test func downwindIsLouderThanUpwind() throws {
        let atmosphere = CloudAtmosphere(
            groundTemperature: 288.15, groundPressure: 101_325, lapseRate: 0.0065, tropopause: 11_000)
        let wind = CloudWind(speed: 8, direction: 0, ceiling: 3000)
        let downwind = LongRangeBlast.Profile(atmosphere: atmosphere, wind: wind, bearing: 0)
        let upwind = LongRangeBlast.Profile(atmosphere: atmosphere, wind: wind, bearing: .pi)
        let ranges = [10_000.0]
        let down = try #require(LongRangeBlast.blast(mass: 1e6, profile: downwind, ranges: ranges).first)
        let up = try #require(LongRangeBlast.blast(mass: 1e6, profile: upwind, ranges: ranges).first)
        #expect(down.peakFactor > 1.2)
        #expect(up.peakFactor < 0.8)
    }
}
