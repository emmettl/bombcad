import Foundation

/// `blastmodel long-range`: a surface burst's blast carried far through layered, moving air
/// along one bearing (`LongRangeBlast`, docs/long-range-blast.md), beside the same in still air.
///
/// ```
/// blastmodel long-range --mass 1e6 [--ranges 2000,5000,10000 | --from 1000 --to 30000 --count 12]
///     [--sounding las-vegas.csv | --lapse 6.5 --ground-temperature 288.15 | --gradient 0.02]
///     [--inversion 300,8] [--wind 5,270[,10,0.143]] [--bearing 90]
///     [--source-height 2] [--receiver-height 2] [--height 4000] [--narrow] [--csv out.csv] [--waves waves.csv]
/// ```
///
/// Bearings and wind directions are compass degrees: the bearing the way the blast goes, the wind
/// the way it blows from, as weather reports give it. `--lapse` is in K/km (the standard
/// atmosphere's 6.5 by default); `--inversion h,dT` warms the air by dT kelvin from the ground to h
/// metres (linearly) above that; `--gradient` replaces it all with still air whose sound speed
/// rises by that much (s⁻¹) a metre. `--wind speed,from[,height,exponent]`: a power-law wind,
/// speed in m/s at `height` (10 m).
package enum LongRangeStudy {
    package static func run(_ args: [String]) throws {
        func value(_ name: String) -> String? {
            args.firstIndex(of: "--" + name).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        }
        func numbers(_ name: String) -> [Double]? {
            value(name).map { $0.split(separator: ",").compactMap { Double($0) } }
        }
        func invalid(_ message: String) -> CocoaError {
            CocoaError(.coderInvalidValue, userInfo: [NSLocalizedDescriptionKey: message])
        }
        let mass = Double(value("mass") ?? "1e6") ?? 1e6
        let ranges: [Double]
        if let list = numbers("ranges") {
            ranges = list.sorted()
        } else {
            let from = Double(value("from") ?? "1000") ?? 1000
            let to = Double(value("to") ?? "30000") ?? 30000
            let count = Int(value("count") ?? "12") ?? 12
            ranges = (0..<count).map { from * pow(to / from, Double($0) / Double(max(count - 1, 1))) }
        }
        guard mass > 0, let nearest = ranges.first, nearest / cbrt(mass) >= 0.2 else {
            throw invalid("The charge must be positive and every range at least 0.2 m/kg^(1/3) from it.")
        }
        let bearing = Double(value("bearing") ?? "90") ?? 90
        // The scene's x axis east and y north: a compass bearing β is π/2 − β anticlockwise from x.
        let along = (90 - bearing) * .pi / 180
        var grid = LongRangeBlast.Grid()
        if let height = value("height").flatMap(Double.init) { grid.height = height }
        if args.contains("--narrow") { grid.wideAngle = false }
        let top = max(grid.height * 1.5, 20_000)
        let profile: LongRangeBlast.Profile
        let described: String
        if let gradient = value("gradient").flatMap(Double.init) {
            profile = .linear(gradient: gradient, top: top)
            described = "still air, sound speed rising \(gradient) m/s a metre"
        } else if let path = value("sounding") {
            let sounding = try CloudSounding(wyomingCSV: String(contentsOfFile: path, encoding: .utf8))
            profile = LongRangeBlast.Profile(sounding: sounding, bearing: along, north: .pi / 2)
            described = "the sounding \(URL(filePath: path).lastPathComponent)"
        } else {
            let lapse = (Double(value("lapse") ?? "6.5") ?? 6.5) / 1000
            let ground = Double(value("ground-temperature") ?? "288.15") ?? 288.15
            let atmosphere = CloudAtmosphere(
                groundTemperature: ground, groundPressure: 101_325, lapseRate: lapse, tropopause: 11_000)
            var wind: CloudWind?
            if let parts = numbers("wind"), parts.count >= 2 {
                // Blowing from `parts[1]`: towards the compass bearing opposite.
                let towards = (90 - (parts[1] + 180)) * .pi / 180
                wind = CloudWind(
                    speed: parts[0], direction: towards, height: parts.count > 2 ? parts[2] : 10,
                    exponent: parts.count > 3 ? parts[3] : 1.0 / 7, ceiling: 3000)
            }
            var base = LongRangeBlast.Profile(atmosphere: atmosphere, wind: wind, bearing: along, top: top)
            var words = "a lapse of \(lapse * 1000) K/km from \(ground) K"
            if let wind, let parts = numbers("wind") {
                words += ", wind \(wind.speed) m/s from \(parts[1])°"
            }
            if let inversion = numbers("inversion"), inversion.count == 2, inversion[0] > 0 {
                let (height, warming) = (inversion[0], inversion[1])
                base.speeds = base.speeds.indices.map { index in
                    let z = Double(index) * base.spacing
                    let temperature = atmosphere(z).temperature + warming * min(z, height) / height
                    let c = LongRangeBlast.soundSpeed(temperature: temperature)
                    return base.speeds[index]
                        - LongRangeBlast.soundSpeed(temperature: atmosphere(z).temperature) + c
                }
                words += ", warmed \(warming) K up to \(height) m"
            }
            profile = base
            described = words
        }
        let sourceHeight = Double(value("source-height") ?? "2") ?? 2
        let receiverHeight = Double(value("receiver-height") ?? "2") ?? 2
        print(
            "\(mass) kg TNT, bearing \(bearing)°, \(described); charge \(sourceHeight) m up, receivers \(receiverHeight) m up"
        )
        let clock = ContinuousClock()
        let start = clock.now
        let points = LongRangeBlast.blast(
            mass: mass, profile: profile, ranges: ranges, sourceHeight: sourceHeight,
            receiverHeight: receiverHeight,
            grid: grid)
        print(
            "range_m,still_peak_Pa,peak_Pa,peak_factor,still_impulse_Pa_s,impulse_Pa_s,impulse_factor,still_arrival_s,arrival_s"
        )
        var csv =
            "range_m,still_peak_Pa,peak_Pa,peak_factor,still_impulse_Pa_s,impulse_Pa_s,impulse_factor,still_arrival_s,arrival_s\n"
        for point in points {
            let line = [
                point.range, point.still.peak, point.peak, point.peakFactor, point.still.impulse,
                point.impulse,
                point.impulseFactor, point.still.arrival, point.arrival,
            ].map { String(format: "%.4g", $0) }.joined(separator: ",")
            print(line)
            csv += line + "\n"
        }
        print("in \(clock.now - start)")
        if let path = value("csv") { try csv.write(toFile: path, atomically: true, encoding: .utf8) }
        if let path = value("waves") {
            // Each range's received and still waves, over the still peak, against time from the
            // still arrival.
            var text = "range_m,time_s,received,still\n"
            for point in points {
                for (i, pair) in zip(point.wave, point.stillWave).enumerated() {
                    text += "\(point.range),\(point.start + Double(i) * point.step),\(pair.0),\(pair.1)\n"
                }
            }
            try text.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
