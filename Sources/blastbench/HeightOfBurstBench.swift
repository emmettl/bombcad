import BlastCore
import BlastModel
import Foundation
import simd

/// `blastbench hob [--heights 0.8,2,4] [--dx 0.04] [--range 8] [--up 0,0.4] [--out file.csv]`: a 1 kg
/// TNT charge over rigid, level ground at each scaled height (m/kg^(1/3)), and once on the ground,
/// in the full air model; the raised charge's incident peak and impulse at gauges along the ground,
/// over the surface burst's at the same straight distance in the same air, against
/// `HeightOfBurst.factors` (docs/height-of-burst.md, "Judged against the air model"). A quarter of
/// the air is solved: the faces through the charge's vertical axis reflect, as the ground does.
func runHeightOfBurst() throws {
    let heights =
        option("heights").map { $0.split(separator: ",").compactMap { Double($0) } } ?? [0.8, 2, 4]
    let cellSize = option("dx").flatMap { Float($0) } ?? 0.04
    let range = option("range").flatMap { Float($0) } ?? 8
    let ups = option("up").map { $0.split(separator: ",").compactMap { Float($0) } } ?? [0, 0.4]
    // The gauges lie along a line 30° off the x axis, clear of both symmetry faces.
    let direction = SIMD2<Float>(cos(Float.pi / 6), sin(Float.pi / 6))
    // The finest cell, refined or not: the ground gauges sit a quarter of it up.
    var refinement = SolverConfiguration()
    configureRefinement(&refinement)
    let finest =
        refinement.refinement > 1
        ? Int(pow(Double(refinement.refinement), Double(refinement.refinementLevels))) : 1
    let ranges = stride(from: Float(0.25), through: range, by: 0.25).map { $0 }

    struct Reading {
        var range: Float
        var up: Float
        var peak: Double
        var impulse: Double
    }

    func run(height: Double) throws -> [Reading] {
        let h = Float(height)
        let side = range + 1.5
        var gauges: [Gauge] = []
        for up in ups {
            for r in ranges {
                // A quarter of a cell up at the ground, in the air cell against it (as `closeair`).
                let z = up > 0 ? up : 0.25 * cellSize / Float(finest)
                gauges.append(Gauge("r\(r) z\(up)", at: SIMD3(direction.x * r, direction.y * r, z)))
            }
        }
        var scenario = Scenario(
            name: "Height of burst \(height)", domainSize: SIMD3(side, side, max(h + 3, 4)), boxes: [],
            // A quarter of the charge: each reflecting face it lies on mirrors it, so the air sees
            // 1 kg (in the air, or 1 kg's hemisphere on the ground).
            charge: Charge(mass: 0.25, position: SIMD3(0, 0, h)), gauges: gauges)
        scenario.reflectiveFaces = [.zMin, .xMin, .yMin]
        let solver = try makeAirSolver(scenario, cellSize: cellSize)
        let farthest = Double(sqrt(side * side + h * h))
        // Past the last gauge's arrival and positive phase (about 12 and 5 ms at 8.5 m from 1 kg).
        let until = farthest / 340 + 0.01
        var clock = ContinuousClock.now
        while solver.time < until {
            let batch = solver.advance(until: until)
            guard batch.steps > 0, batch.isStable else {
                print(
                    "  stopped at \(format(solver.time * 1000, 2)) ms: \(batch.steps) steps, stable \(batch.isStable)"
                )
                break
            }
        }
        let took = ContinuousClock.now - clock
        clock = .now
        print(
            "height \(format(height, 2)) m: \(solver.grid.cellCount) cells, to \(format(solver.time * 1000, 1)) ms in \(took)"
        )
        let ambient = scenario.atmosphere.pressure
        var readings: [Reading] = []
        for (index, gauge) in scenario.gauges.enumerated() {
            let samples = solver.gaugeHistories[index]
            let peak = Double((samples.map(\.pressure).max() ?? ambient) - ambient)
            var impulse = 0.0
            for (a, b) in zip(samples, samples.dropFirst()) {
                impulse += (b.time - a.time) * Double(max(0.5 * (a.pressure + b.pressure) - ambient, 0))
            }
            let r = simd_length(SIMD2(gauge.position.x, gauge.position.y))
            let up = gauge.position.z < 0.05 ? 0 : gauge.position.z
            readings.append(Reading(range: r, up: up, peak: peak, impulse: impulse))
        }
        return readings
    }

    let surface = try run(height: 0)
    let ground = surface.filter { $0.up == 0 }.sorted { $0.range < $1.range }
    /// The surface burst in this air at a straight distance, log-linear between its ground gauges.
    func surfaceAt(_ distance: Float) -> (peak: Double, impulse: Double)? {
        guard let i = ground.indices.dropLast().last(where: { ground[$0].range <= distance }),
            distance <= ground.last!.range
        else { return nil }
        let a = ground[i]
        let b = ground[i + 1]
        let f = Double(log(distance / a.range) / log(b.range / a.range))
        return (
            exp(log(a.peak) + f * log(b.peak / a.peak)), exp(log(a.impulse) + f * log(b.impulse / a.impulse))
        )
    }
    var rows = [
        "height_m,range_m,up_m,distance_m,peak_pa,impulse_pas,surface_peak_pa,surface_impulse_pas,"
            + "model_peak_factor,model_impulse_factor,ufc_peak_factor,ufc_impulse_factor,mach,outside"
    ]
    print("The surface burst in this air against Kingery-Bulmash (peak, impulse), at the ground:")
    for reading in ground where reading.range >= 1 && Int(reading.range * 4) % 4 == 0 {
        guard let point = KingeryBulmash.point(at: Double(reading.range)) else { continue }
        print(
            "  \(format(Double(reading.range), 1)) m: \(format(reading.peak / point.incidentPressure, 2)), "
                + format(reading.impulse / point.incidentImpulse(mass: 1), 2))
        rows.append(
            "0,\(reading.range),0,\(reading.range),\(reading.peak),\(reading.impulse),\(point.incidentPressure),"
                + "\(point.incidentImpulse(mass: 1)),,,,,,")
    }
    for height in heights {
        let raised = try run(height: height)
        print(
            "Charge \(format(height, 2)) m/kg^(1/3) up: raised over surface, the model's / the UFC's (peak; impulse)"
        )
        for reading in raised {
            let distance = sqrt(
                reading.range * reading.range + (Float(height) - reading.up) * (Float(height) - reading.up))
            guard let base = surfaceAt(distance) else { continue }
            let model = (reading.peak / base.peak, reading.impulse / base.impulse)
            let ufc = HeightOfBurst.factors(
                chargeHeightM: height, groundRangeM: Double(reading.range), targetHeightM: Double(reading.up),
                distanceM: Double(distance), mass: 1)
            rows.append(
                "\(height),\(reading.range),\(reading.up),\(distance),\(reading.peak),\(reading.impulse),"
                    + "\(base.peak),\(base.impulse),\(model.0),\(model.1),\(ufc.peak),\(ufc.impulse),\(ufc.mach),\(ufc.outsideCharts)"
            )
            if Int(reading.range * 4) % 4 == 0 {
                print(
                    "  r \(format(Double(reading.range), 1)) z \(format(Double(reading.up), 1)): "
                        + "\(format(model.0, 2)) / \(format(ufc.peak, 2)); \(format(model.1, 2)) / \(format(ufc.impulse, 2))"
                        + (ufc.mach > 0.5 ? " Mach" : ""))
            }
        }
    }
    if let path = option("out") {
        try rows.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
