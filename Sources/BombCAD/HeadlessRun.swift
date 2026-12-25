import BlastCore
import DocumentKit
import Foundation
import Metal

/// `BombCAD run`: runs a saved project to completion without a window and keeps the result as a
/// saved run. It drives the same `SimulationModel` as the app and its sweeps, so a run here gives
/// the same answer as one in the app.
@MainActor
enum HeadlessRun {
    static let usage = """
        Usage: BombCAD run <project.bombcad | layout.json> [--name <name>] [--out <new.bombcad>]
                           [--csv <file.csv>] [--resolution coarse|medium|fine|<metres>] [--mass <kg TNT>]
                           [--charge <kg>@<x>,<y>,<z>[+<delay ms>]]…
                           [--advise peak:20%|impulse:15%|deflection:30%|time:10m]
                           [--surrogate <file.json> [--surrogate-yields <samples.csv> | --surrogate-yield-within <factor>]
                            [--surrogate-terms deep-city-outline|deep-city|clear-top|fitted|…]]
                           [--duration <seconds>] [--ground rigid|soil|<MN/m³>|<ground type>] [--water-table <m>|deep]
                           [--usd <scene.usda>] [--vdb <folder>
                           [--vdb-fields overpressure,shock,peak,impulse]] [--frame-interval <ms>]
                           [--fragments <spec.json> [--casing <wall m>,<inside diameter m>[,steel|castIron]]
                            [--fragment-results <file.json>]]
                           [--thermal <spec.json> [--thermal-results <file.json>]]
                           [--cloud <spec.json> [--sounding <sounding.csv>] [--cloud-results <file.json>]]
                           [--ground-shock <spec.json> [--ground-results <file.json>]]
                           [--envelope-results <file.json>] [--envelope-histories <file.json>] [--envelope-damage <file.json>]
                           [--envelope-window <seconds>]
                           [--debris-results <file.json>] [--standing <file.json>]
                           [--consumer <ssh host> | auto | fragments=<where>,thermal=<where>,ground=<where>]
                           [--worker <ssh host>]…

        Runs the project's simulation to its duration and prints a summary. --out writes a copy of
        the project with the run added to its saved runs; --csv writes the gauge and deflection
        histories. --usd writes the scene for rendering elsewhere, with the structure's surface,
        and --vdb the air as OpenVDB volumes, a file a frame, both every --frame-interval
        milliseconds of simulated time (1 by default); --vdb-fields picks the volumes' grids,
        overpressure and shock unless it says otherwise. --fragments flies a cased charge's fragments
        and tracers through the blast, one way, frame by frame; they go into the USD scene and, with
        --fragment-results, a JSON file. --casing gives the casing's wall thickness and inside
        diameter in metres, and its metal, so that the fragments follow Mott's scaling. --envelope-results writes individual stationary-building
        surface records as JSON; scenes with envelopes collect compact surface summaries in kept
        runs and CSV too. --envelope-histories writes each building component's pressure history
        (wall, slab and roof panels, panes, façade strips; both sides, 0.1 ms bins) as JSON, for a
        damage model. --envelope-damage judges each envelope building one way from those histories
        (concrete panels' levels between fixed and simply supported edges, panes broken and when,
        the inside through them, the glass's hazard by GSA's conditions and ASTM F1642's ratings)
        and writes it as JSON; each building's line is printed too. A structure making rubble
        (rubbleParticles) has its debris flown on to where it lands and judged against the
        hazardous-fragment criteria, as fragments are; --debris-results writes it as JSON.
        --envelope-window starts each component's history when the blast reaches it (500 Pa on
        either side) and keeps that many seconds of it, not the whole run: across a district, the
        bins stay fine.
        --thermal reckons the fireball's thermal radiation on the ground and the scene's faces,
        frame by frame; the receivers go into the USD scene and, with --thermal-results, a JSON
        file. --cloud hands the hot gas left at the end of the run over to a model of the
        fireball's rise and cloud, followed for minutes after; the cloud goes into the USD scene,
        after the run's frames, and, with --cloud-results, a JSON file; --sounding reads a measured
        atmosphere for it, in the University of Wyoming archive's comma-separated values, in place
        of the standard one. --ground-shock estimates
        the ground's shaking under chosen points from the overpressure the run records on the
        ground, frame by frame; --ground-results writes it as JSON. Each of these three runs here
        unless --consumer places it on another Mac over SSH, <where> being local or an SSH host;
        models on one Mac share a connection to it, and a host alone places the fragments. auto,
        alone or as a model's <where>, places by cost among this Mac and each --worker: each
        Mac's cost a frame is probed before the run and the run's own taken from the last run
        of the same inputs (until there is one, a model goes elsewhere only if that Mac is quicker
        at it than the time it would take from the blast here).
        --advise prints the cheapest settings of the air that meet a fidelity target, or the best
        within a time, by the standing's error bands and the cost model, and does not run.
        --surrogate takes a first look at the envelope buildings' damage in seconds, without
        running the air: each component's load from its distance, facing and the buildings in the
        way (Kingery–Bulmash corrected by terms fitted to BombCAD's district runs), judged as a
        run's are. It writes the damage as JSON, marked as an estimate with its error band, and
        does not run. With it each map building side's chance that its glass breaks and that it is
        blown out, drawn over the yield (from `scenebench infer-charge --samples`' masses with
        --surrogate-yields, or within --surrogate-yield-within either way nine times in ten, 1.5 by
        default), each building's glass strength and the estimate's own scatter: the glass only.
        --surrogate-terms names the façade terms and scatter: deep-city-outline, the default since
        28 October 2026, refitted on runs whose top clears the far façades, with far terms for
        façades deep in a city, each wall facing as its building's map outline (a district laid out
        before 28 October has none and keeps the cells' facing; emmettl/bombcad-work#104, #109);
        deep-city, the same facing as the cells, the default from 25 October; clear-top, without
        the far terms, the default earlier that day, and fitted, those of 23 October, for earlier
        records; deep-city-outline-front, deep-city-front and clear-top-front, each with the
        glass's pulses arriving with a front (candidates, emmettl/bombcad-work#103).
        --charge adds a further charge of that much TNT at x, y, z m, fired the delay after the
        main charge (with it if none); give it again for more.
        --resolution and --mass change the inputs as a sweep case would, and --ground what the
        structures' debris lands on: the hard ground, or soil (50 MN/m³ unless a subgrade modulus is
        given, 10 to 150). A ground type (rock, soilOverSandstone, playa, alluvium, clay,
        glacialSoil, clayShale, saturated) also digs each charge's crater, estimated and drawn after
        the run, and leaves the air less of a charge near it; --water-table sets how far down the
        water table is, which keeps a crater shallow (at the surface for saturated soil unless
        given). The project itself is never modified. The summary ends with the standing of each result (docs/standing.md), which
        --standing writes as JSON and the USD scene, the volumes and the results files carry too.
        """

    struct Options: Equatable {
        var project: URL
        var name: String?
        var out: URL?
        var csv: URL?
        var resolution: Resolution?
        var mass: Float?
        /// Further charges, after the project's own.
        var charges: [Charge] = []
        var duration: Double?
        /// With `--ground`, what the structures' debris lands on: soil of this subgrade modulus
        /// (Pa/m), or, as `.some(nil)`, the hard ground.
        var ground: Float??
        /// With `--ground` naming a type, what the ground is made of (with its debris modulus); with
        /// `--water-table`, metres down to the water table, or, as `.some(nil)`, deep.
        var groundType: GroundType?
        var waterTable: Float??
        var usd: URL?
        /// A new folder for the air's volumes, one OpenVDB file a frame, and their grids.
        var vdb: URL?
        var vdbFields = BlastSolver.defaultVolumeFields
        /// A cased charge's fragments to fly through the blast, where, and where their results go.
        var fragments: FragmentSpec?
        /// Where each consumer runs, by name (fragments, thermal, ground): "local", an SSH
        /// host, or "auto", by cost among this Mac and `workers`; here unless named.
        var consumers: [String: String] = [:]
        /// The other Macs `auto` may place consumers on.
        var workers: [String] = []
        var fragmentResults: URL?
        /// The fireball's thermal radiation on the scene, and where its results go.
        var thermal: ThermalSpec?
        var thermalResults: URL?
        /// The fireball's rise and cloud after the run, and where its results go.
        var cloud: CloudSpec?
        var cloudResults: URL?
        /// Ground points whose shaking to estimate from the air on the ground, and where the
        /// estimates go.
        var groundShock: GroundShockSpec?
        var envelopeResults: URL?
        /// Where each envelope component's pressure history goes, as JSON.
        var envelopeHistories: URL?
        var envelopeDamage: URL?
        /// Seconds of each component's history kept from when the blast reaches it; nil for the
        /// whole run from t = 0.
        var envelopeWindow: Double?
        /// The run as the app runs it (a run sent from the app to a Mac nearby,
        /// emmettl/bombcad-work#73): the project's own fragments, thermal radiation, ground points
        /// and cloud fed alongside here, the envelopes' component histories kept (and so their
        /// glazing vented and close-in charges breaching, as a run in the app does), and the run
        /// kept once they have all caught up, their results in it.
        var asApp = false
        /// Where the structures' debris landings and their hazard go, as JSON.
        var debrisResults: URL?
        var groundResults: URL?
        /// Where the standing of the run's results goes, as JSON.
        var standing: URL?
        /// Whole milliseconds of simulated time between frames of `usd` and `vdb`.
        var frameInterval = 1
        /// With `--advise`, the target to advise settings for; the project is then not run.
        var advise: AdvisorTarget?
        /// With `--surrogate`, where the first look's damage goes; the project is then not run.
        var surrogate: URL?
        /// The first look's yields to draw its glass chances over: a posterior's samples (their
        /// first column the log10 of the mass in kg), or within a factor either way.
        var surrogateYields: URL?
        var surrogateYieldWithin = 1.5
        /// The first look's façade terms and load scatter (`--surrogate-terms`).
        var surrogateTerms = FacadeLoadSurrogate.TermSet.adopted

        /// The consumers `--consumer` can place.
        static let consumerNames = ["fragments", "thermal", "ground"]

        /// Where the consumer `name` runs: "local", an SSH host or "auto".
        func place(_ name: String) -> String { consumers[name] ?? "local" }

        /// A charge from `<kg>@<x>,<y>,<z>[+<delay ms>]`.
        static func charge(_ text: String) throws -> Charge {
            let invalid = ProjectFileError.invalid(
                "--charge takes <kg>@<x>,<y>,<z>[+<delay ms>], such as 10@20,15,0+5.")
            let parts = text.split(separator: "@", maxSplits: 1)
            guard parts.count == 2, let mass = Float(parts[0]), mass > 0 else { throw invalid }
            let placed = parts[1].split(separator: "+", maxSplits: 1)
            let numbers = placed[0].split(separator: ",").compactMap { Float($0) }
            guard numbers.count == 3 else { throw invalid }
            var delay: Float?
            if placed.count == 2 {
                guard let ms = Float(placed[1]), ms >= 0, ms.isFinite else { throw invalid }
                delay = ms > 0 ? ms / 1000 : nil
            }
            return Charge(mass: mass, position: SIMD3(numbers[0], numbers[1], numbers[2]), delay: delay)
        }

        static func parse(_ arguments: [String]) throws -> Options {
            var positional: [String] = []
            var values: [String: String] = [:]
            var workers: [String] = []
            var charges: [Charge] = []
            var index = 0
            while index < arguments.count {
                let argument = arguments[index]
                if argument.hasPrefix("--") {
                    let key = String(argument.dropFirst(2))
                    guard
                        [
                            "name", "out", "csv", "resolution", "mass", "duration", "usd", "vdb",
                            "vdb-fields", "fragments",
                            "consumer", "fragment-results", "casing", "thermal", "thermal-results", "cloud",
                            "cloud-results", "sounding", "ground-shock", "ground-results", "envelope-results",
                            "envelope-histories", "envelope-damage", "envelope-window", "debris-results",
                            "frame-interval", "worker", "standing", "advise", "ground", "water-table",
                            "surrogate", "surrogate-yields", "surrogate-yield-within", "surrogate-terms",
                            "charge",
                        ]
                        .contains(key)
                    else {
                        throw ProjectFileError.invalid("Unknown option \(argument).")
                    }
                    guard index + 1 < arguments.count,
                        values[key] == nil || key == "worker" || key == "charge"
                    else {
                        throw ProjectFileError.invalid("Give \(argument) one value.")
                    }
                    if key == "worker" { workers.append(arguments[index + 1]) }
                    if key == "charge" { charges.append(try Self.charge(arguments[index + 1])) }
                    values[key] = arguments[index + 1]
                    index += 2
                } else {
                    positional.append(argument)
                    index += 1
                }
            }
            guard positional.count == 1 else { throw ProjectFileError.invalid("Name one project to run.") }
            var options = Options(project: URL(filePath: positional[0]))
            options.charges = charges
            options.name = values["name"]
            options.out = values["out"].map { URL(filePath: $0) }
            options.csv = values["csv"].map { URL(filePath: $0) }
            options.envelopeResults = values["envelope-results"].map { URL(filePath: $0) }
            options.envelopeHistories = values["envelope-histories"].map { URL(filePath: $0) }
            options.envelopeDamage = values["envelope-damage"].map { URL(filePath: $0) }
            if let text = values["envelope-window"] {
                guard let seconds = Double(text), seconds > 0, seconds.isFinite else {
                    throw ProjectFileError.invalid("--envelope-window takes a time in seconds above 0.")
                }
                options.envelopeWindow = seconds
            }
            options.debrisResults = values["debris-results"].map { URL(filePath: $0) }
            options.standing = values["standing"].map { URL(filePath: $0) }
            options.surrogate = values["surrogate"].map { URL(filePath: $0) }
            options.surrogateYields = values["surrogate-yields"].map { URL(filePath: $0) }
            if let text = values["surrogate-yield-within"] {
                guard let factor = Double(text), factor >= 1, factor.isFinite else {
                    throw ProjectFileError.invalid("--surrogate-yield-within takes a factor of 1 or more.")
                }
                options.surrogateYieldWithin = factor
            }
            if let text = values["surrogate-terms"] {
                guard let terms = FacadeLoadSurrogate.TermSet(rawValue: text) else {
                    throw ProjectFileError.invalid(
                        "--surrogate-terms takes "
                            + FacadeLoadSurrogate.TermSet.allCases.map(\.rawValue).joined(separator: ", ")
                            + ".")
                }
                options.surrogateTerms = terms
            }
            if options.surrogateYields != nil || values["surrogate-yield-within"] != nil
                || values["surrogate-terms"] != nil,
                options.surrogate == nil
            {
                throw ProjectFileError.invalid(
                    "--surrogate-yields, --surrogate-yield-within and --surrogate-terms need --surrogate.")
            }
            if let text = values["advise"] {
                guard let target = AdvisorTarget(text: text) else {
                    throw ProjectFileError.invalid(
                        "--advise takes peak:20%, impulse:15%, deflection:30% or time:10m.")
                }
                options.advise = target
            }
            if let text = values["resolution"] {
                guard let resolution = Resolution(text: text) else {
                    throw ProjectFileError.invalid(
                        "Resolution must be coarse, medium, fine or a cell size in metres from 0.01 to 200.")
                }
                options.resolution = resolution
            }
            if let text = values["mass"] {
                guard let mass = Float(text) else { throw ProjectFileError.invalid("Mass must be a number.") }
                options.mass = mass
            }
            if let text = values["ground"] {
                switch text {
                case "rigid":
                    options.ground = .some(nil)
                    options.groundType = .rigid
                case "soil": options.ground = .some(SolverConfiguration.soilSubgradeModulus)
                case let name where GroundType(rawValue: name) != nil:
                    let type = GroundType(rawValue: name)!
                    options.groundType = type
                    options.ground = .some(type.debrisModulus)
                default:
                    guard let modulus = Float(text).map({ $0 * 1e6 }),
                        SolverConfiguration.soilSubgradeRange.contains(modulus)
                    else {
                        throw ProjectFileError.invalid(
                            "--ground takes rigid, soil, a subgrade modulus from 10 to 150 MN/m³, or a ground type: "
                                + GroundType.allCases.map(\.rawValue).joined(separator: ", ") + ".")
                    }
                    options.ground = .some(modulus)
                }
            }
            if let text = values["water-table"] {
                if text == "deep" {
                    options.waterTable = .some(nil)
                } else {
                    guard let depth = Float(text), depth.isFinite, depth >= 0, depth <= 1000 else {
                        throw ProjectFileError.invalid("--water-table takes deep or a depth in metres.")
                    }
                    options.waterTable = .some(depth)
                }
            }
            if let text = values["duration"] {
                guard let duration = Double(text), duration.isFinite, duration > 0 else {
                    throw ProjectFileError.invalid("Duration must be a positive number of seconds.")
                }
                options.duration = duration
            }
            options.usd = values["usd"].map { URL(filePath: $0) }
            options.vdb = values["vdb"].map { URL(filePath: $0, directoryHint: .isDirectory) }
            if let text = values["vdb-fields"] {
                guard options.vdb != nil else { throw ProjectFileError.invalid("--vdb-fields needs --vdb.") }
                let fields = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                guard !fields.isEmpty, Set(fields).count == fields.count,
                    fields.allSatisfy(BlastSolver.volumeFields.contains)
                else {
                    throw ProjectFileError.invalid(
                        "--vdb-fields takes some of "
                            + BlastSolver.volumeFields.joined(separator: ", ") + ", each once.")
                }
                options.vdbFields = fields
            }
            if let path = values["fragments"] {
                let spec = try JSONDecoder().decode(
                    FragmentSpec.self, from: Data(contentsOf: URL(filePath: path)))
                try spec.validate()
                options.fragments = spec
            }
            if let text = values["casing"] {
                guard var spec = options.fragments else {
                    throw ProjectFileError.invalid("--casing needs --fragments.")
                }
                let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                guard (2...3).contains(parts.count), let thickness = Float(parts[0]),
                    let diameter = Float(parts[1]),
                    thickness.isFinite, diameter.isFinite, thickness > 0, diameter > 0
                else {
                    throw ProjectFileError.invalid(
                        "--casing takes the wall thickness and inside diameter in metres, and optionally steel or castIron."
                    )
                }
                spec.wallThickness = thickness
                spec.innerDiameter = diameter
                if parts.count == 3 {
                    guard let metal = CasingMetal(rawValue: parts[2]) else {
                        throw ProjectFileError.invalid("--casing's metal is steel or castIron.")
                    }
                    spec.metal = metal
                }
                try spec.validate()
                options.fragments = spec
            }
            options.fragmentResults = values["fragment-results"].map { URL(filePath: $0) }
            if options.fragmentResults != nil, options.fragments == nil {
                throw ProjectFileError.invalid("--fragment-results needs --fragments.")
            }
            if let path = values["thermal"] {
                let spec = try JSONDecoder().decode(
                    ThermalSpec.self, from: Data(contentsOf: URL(filePath: path)))
                try spec.validate()
                options.thermal = spec
            }
            options.thermalResults = values["thermal-results"].map { URL(filePath: $0) }
            if options.thermalResults != nil, options.thermal == nil {
                throw ProjectFileError.invalid("--thermal-results needs --thermal.")
            }
            if let path = values["cloud"] {
                var spec = try JSONDecoder().decode(
                    CloudSpec.self, from: Data(contentsOf: URL(filePath: path)))
                if let sounding = values["sounding"] {
                    spec.sounding = try CloudSounding(
                        wyomingCSV: String(contentsOf: URL(filePath: sounding), encoding: .utf8))
                }
                try spec.validate()
                options.cloud = spec
            } else if values["sounding"] != nil {
                throw ProjectFileError.invalid("--sounding needs --cloud.")
            }
            options.cloudResults = values["cloud-results"].map { URL(filePath: $0) }
            if options.cloudResults != nil, options.cloud == nil {
                throw ProjectFileError.invalid("--cloud-results needs --cloud.")
            }
            if let path = values["ground-shock"] {
                let spec = try JSONDecoder().decode(
                    GroundShockSpec.self, from: Data(contentsOf: URL(filePath: path)))
                try spec.validate()
                options.groundShock = spec
            }
            options.groundResults = values["ground-results"].map { URL(filePath: $0) }
            if options.groundResults != nil, options.groundShock == nil {
                throw ProjectFileError.invalid("--ground-results needs --ground-shock.")
            }
            if let value = values["consumer"] {
                // A bare place is the fragments', as before there were others, but for auto,
                // which places every model given.
                let given = Self.consumerNames.filter { name in
                    name == "fragments"
                        ? options.fragments != nil
                        : name == "thermal" ? options.thermal != nil : options.groundShock != nil
                }
                let pairs =
                    value.contains("=")
                    ? value.split(separator: ",").map(String.init)
                    : value == "auto" ? given.map { "\($0)=auto" } : ["fragments=\(value)"]
                for pair in pairs {
                    let parts = pair.split(separator: "=", maxSplits: 1).map {
                        $0.trimmingCharacters(in: .whitespaces)
                    }
                    guard parts.count == 2, Self.consumerNames.contains(parts[0]),
                        options.consumers[parts[0]] == nil
                    else {
                        throw ProjectFileError.invalid(
                            "--consumer takes a place, or fragments=, thermal= and ground= each with one.")
                    }
                    let needed = [
                        "fragments": "--fragments", "thermal": "--thermal", "ground": "--ground-shock",
                    ]
                    guard
                        parts[0] == "fragments"
                            ? options.fragments != nil
                            : parts[0] == "thermal" ? options.thermal != nil : options.groundShock != nil
                    else {
                        throw ProjectFileError.invalid("--consumer \(parts[0])= needs \(needed[parts[0]]!).")
                    }
                    if parts[1] != "local", parts[1] != "auto" { try RemoteSweepWorker.validate(parts[1]) }
                    options.consumers[parts[0]] = parts[1]
                }
            }
            guard Set(workers).count == workers.count else {
                throw ProjectFileError.invalid("Name each --worker host once.")
            }
            for host in workers { try RemoteSweepWorker.validate(host) }
            options.workers = workers
            if options.consumers.values.contains("auto") != !workers.isEmpty {
                throw ProjectFileError.invalid(
                    workers.isEmpty
                        ? "--consumer auto needs a --worker to place models on."
                        : "--worker names a Mac for --consumer auto.")
            }
            if let text = values["frame-interval"] {
                guard
                    options.usd != nil || options.vdb != nil || options.fragments != nil
                        || options.thermal != nil || options.groundShock != nil
                else {
                    throw ProjectFileError.invalid(
                        "--frame-interval needs --usd, --vdb, --fragments, --thermal or --ground-shock.")
                }
                guard let interval = Int(text), interval > 0 else {
                    throw ProjectFileError.invalid(
                        "The frame interval must be a whole number of milliseconds.")
                }
                options.frameInterval = interval
            }
            if let usd = options.usd, usd.pathExtension != "usda" {
                throw ProjectFileError.invalid("The USD scene must end in .usda.")
            }
            for url in [
                options.out, options.csv, options.usd, options.vdb, options.fragmentResults,
                options.thermalResults, options.cloudResults, options.groundResults, options.envelopeResults,
                options.envelopeHistories, options.envelopeDamage, options.debrisResults, options.standing,
                options.surrogate,
            ]
            .compactMap({ $0 })
            where FileManager.default.fileExists(atPath: url.path) {
                throw ProjectFileError.invalid("\(url.path) already exists; choose a new path.")
            }
            if let out = options.out, out.pathExtension != "bombcad" {
                throw ProjectFileError.invalid("The output project must end in .bombcad.")
            }
            return options
        }
    }

    /// The run's inputs: the project's, changed as a sweep case would change them.
    nonisolated static func inputs(for document: ProjectDocument, options: Options) throws -> SimulationInputs
    {
        guard let settings = document.runSettings else {
            throw ProjectFileError.invalid("The project has no simulation settings.")
        }
        var inputs = SimulationInputs(scenario: document.scenario, settings: settings)
        if let resolution = options.resolution {
            inputs = try ParameterSweepPlan(prefix: "Run", parameter: .grid([resolution])).prepare(
                from: inputs)[0]
                .inputs
        }
        if let mass = options.mass {
            inputs = try ParameterSweepPlan(prefix: "Run", parameter: .chargeMass([mass])).prepare(
                from: inputs)[0]
                .inputs
        }
        if !options.charges.isEmpty {
            inputs.scenario.additionalCharges = (inputs.scenario.additionalCharges ?? []) + options.charges
        }
        if let duration = options.duration {
            inputs.settings.duration = duration
        }
        if let ground = options.ground {
            inputs.settings.groundStiffness = ground
        }
        if let type = options.groundType {
            inputs.settings.ground = type == .rigid ? nil : type
            inputs.settings.waterTable = type.typicalWaterTable
        }
        if let table = options.waterTable {
            inputs.settings.waterTable = inputs.settings.ground == nil ? nil : table
        }

        try inputs.validate()
        return inputs
    }

    /// The first of "Headless run", "Headless run 2", … not already among the saved runs.
    nonisolated static func defaultName(avoiding runs: [SavedSimulationRun]) -> String {
        let taken = Set(runs.map { $0.name.lowercased() })
        return (1...).lazy.map { $0 == 1 ? "Headless run" : "Headless run \($0)" }
            .first { !taken.contains($0.lowercased()) }!
    }

    /// Runs the project, writes any requested outputs and returns the kept run.
    static func execute(_ options: Options, costs: ConsumerCostStore? = nil) async throws -> (
        run: SavedSimulationRun, fragments: FragmentResult?, streams: [String], thermal: ThermalResult?,
        cloud: CloudResult?, ground: GroundShockResult?, envelopes: Data?, blastGPUSeconds: Double,
        standing: SceneStanding, hazards: [String]
    ) {
        var document = try ProjectDocument.read(from: options.project)
        // Without --out the earlier runs are not needed, and must not use up the run limit.
        if options.out == nil { document.savedRuns = [] }
        let result = try await perform(document, options: options, costs: costs)
        if let out = options.out {
            try result.document.makeArchive().fileWrapper().write(to: out, originalContentsURL: nil)
        }
        if let csv = options.csv {
            try Data(result.run.csv().utf8).write(to: csv, options: .withoutOverwriting)
        }
        // Each model's results carry its standing beside their own keys, which readers of the
        // results alone pass over.
        let standing = result.standing
        if let url = options.fragmentResults, let fragments = result.fragments {
            try JSONEncoder().encode(WithStanding(fragments, standing[.fragments])).write(
                to: url, options: .withoutOverwriting)
        }
        if let url = options.thermalResults, let thermal = result.thermal {
            try JSONEncoder().encode(WithStanding(thermal, standing[.thermal])).write(
                to: url, options: .withoutOverwriting)
        }
        if let url = options.cloudResults, let cloud = result.cloud {
            try JSONEncoder().encode(WithStanding(cloud, standing[.cloud])).write(
                to: url, options: .withoutOverwriting)
        }
        if let url = options.groundResults, let ground = result.ground {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(WithStanding(ground, standing[.groundShock])).write(
                to: url, options: .withoutOverwriting)
        }
        if let url = options.standing {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(standing).write(to: url, options: .withoutOverwriting)
        }
        if let url = options.envelopeResults, let data = result.envelopes {
            try data.write(to: url, options: .withoutOverwriting)
        }
        if let url = options.envelopeHistories, let data = result.envelopeHistories {
            try data.write(to: url, options: .withoutOverwriting)
        }
        return (
            result.run, result.fragments, result.streams, result.thermal, result.cloud, result.ground,
            result.envelopes, result.blastGPUSeconds, result.standing, result.hazards
        )
    }

    /// Runs `document` as `options` change it, with any `--usd` and `--vdb` exports, and returns
    /// the kept run and the document, its own inputs unchanged, with the run added to its saved
    /// runs. `progress` is told the fraction of the simulated time reached, now and then.
    /// `connect` starts a worker on a host named in `options.consumers`; tests stand in-process
    /// workers in for them. `costs` keeps what the consumers cost, for `auto` to place them by
    /// in this run and later ones. `view` is handed the solver at each frame, the frame's number,
    /// whether it is the run's last sample, which may fall between frames, and what the view draws
    /// over the scene then (`SceneOverlay`, gathered only when asked), for a viewer elsewhere (see
    /// `WatchJob`); the last once the run has finished, and with `asApp` once the models fed
    /// alongside have caught up, so that it holds the damage judged at the end, as a recording's
    /// last frame does. `viewRequest` is asked, before each frame's batch, for what it
    /// will read of the air (a block, the view field) for the GPU to cut out. Cancelling the task stops the run.
    static func perform(
        _ document: ProjectDocument, options: Options, progress: ((Double) -> Void)? = nil,
        consumer injected: (any FrameConsumer)? = nil, costs store: ConsumerCostStore? = nil,
        view: ((BlastSolver, Int, Bool, () -> SceneOverlay) -> Void)? = nil,
        viewRequest: ((BlastSolver) -> FrameRequest)? = nil,
        paused: (() -> Bool)? = nil,
        probeTimeout: Duration? = .seconds(30),
        connect: (String) async throws -> SweepWorkerClient = {
            try await RemoteSweepWorker.connect(host: $0)
        }
    ) async throws -> (
        run: SavedSimulationRun, document: ProjectDocument, fragments: FragmentResult?, streams: [String],
        thermal: ThermalResult?, cloud: CloudResult?, ground: GroundShockResult?, envelopes: Data?,
        blastGPUSeconds: Double, standing: SceneStanding, envelopeHistories: Data?, hazards: [String]
    ) {
        var document = document
        let inputs = try inputs(for: document, options: options)
        // The kept run records the standing of what it keeps; this is the standing of everything the
        // command runs, the models fed alongside included.
        let standing = SceneStanding(
            inputs.settings.standingInputs(
                inputs.scenario, thermal: options.thermal, cloud: options.cloud, fragments: options.fragments,
                groundShock: options.groundShock))
        let volumeMetadata = [
            ("bombcad_standing", standing.compact), ("bombcad_standing_table", standing.table),
        ]
        if options.debrisResults != nil,
            !inputs.scenario.structuralObjects.contains(where: { $0.structure?.rubbleParticles == true })
        {
            throw ProjectFileError.invalid(
                "--debris-results needs a structure that makes rubble (rubbleParticles).")
        }
        for (option, asked) in [
            ("--envelope-results", options.envelopeResults),
            ("--envelope-histories", options.envelopeHistories),
            ("--envelope-damage", options.envelopeDamage),
        ] where asked != nil {
            guard !inputs.scenario.envelopeObjects.isEmpty else {
                throw ProjectFileError.invalid("\(option) requires a scene with envelope buildings.")
            }
        }
        try options.groundShock?.validate(domain: inputs.scenario.domainSize)
        guard document.savedRuns.count < SavedSimulationRun.maximumRuns else {
            throw ProjectFileError.invalid(
                "The project already keeps \(SavedSimulationRun.maximumRuns) runs; remove one first.")
        }
        let name = options.name ?? defaultName(avoiding: document.savedRuns)

        // Start from the case's inputs, so the project's own grid is never allocated first.
        var start = document
        start.scenario = inputs.scenario
        start.runSettings = inputs.settings
        let model = SimulationModel(document: start, playbackSpeed: .unlimited)
        if !options.asApp {
            // A run here flies fragments as `options` says, not as the project's live view does.
            model.fragmentSpec = nil
            // Its fragments still hole the panes they strike, with glazing vented.
            model.paneHoleSpec = options.fragments
            model.groundShockSpec = nil
            // Its radiation and cloud are `--thermal`'s and `--cloud`'s, fed and followed here;
            // the project's own would keep the run waiting on them (emmettl/bombcad-work#73).
            model.thermalSpec = nil
            model.cloudSpec = nil
        }
        let interval = Double(options.frameInterval) * SimulationModel.structureSampleInterval
        // Frames fall on the samples every millisecond, where a run with a structure stops anyway,
        // so exporting does not change the run. Without a structure, only volumes, fragments, the
        // radiation and ground shock ask for frames, and the run then stops at each one, ending a
        // time step there.
        let framed =
            options.vdb != nil || options.fragments != nil || injected != nil || options.thermal != nil
            || options.groundShock != nil || (options.usd != nil && inputs.scenario.structure != nil)
            || view != nil
        // Before the inputs load, which sets the first sample time. The cloud needs only the
        // last sample, at the end of the run, which then stops nowhere else.
        model.airSampleInterval = framed || options.cloud == nil ? interval : inputs.settings.duration
        // As the app, envelopes keep their components' histories, which also vent their glazing.
        model.envelopeHistoriesByDefault = options.asApp
        model.envelopeHistoryOptions =
            options.envelopeHistories == nil && options.envelopeDamage == nil
            ? nil
            : options.envelopeWindow.map { EnvelopeHistoryOptions(windowS: $0, windowFromArrival: true) }
                ?? EnvelopeHistoryOptions(windowS: inputs.settings.duration)
        model.applyExperimentInputs(inputs)
        try await waitUntil(model) { model.experimentIsReady }
        if options.envelopeResults != nil || options.envelopeHistories != nil
            || options.envelopeDamage != nil,
            model.envelopeExposure.isEmpty
        {
            throw ProjectFileError.invalid(model.envelopeExposureStatus)
        }
        let scene = try options.usd.map { url in
            try USDSceneWriter(
                url: url, scenario: inputs.scenario, frameInterval: interval,
                camera: .init(
                    eye: model.camera.eye, target: model.camera.target,
                    verticalFieldOfView: model.camera.fieldOfView),
                volumeFields: options.vdb == nil ? [] : options.vdbFields)
        }
        scene?.standing = standing
        defer { scene?.discard() }
        var finished = false
        if let folder = options.vdb {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        }
        defer {
            if !finished, let folder = options.vdb { try? FileManager.default.removeItem(at: folder) }
        }
        var exportError: Error?
        var streams: [String] = []
        // The models fed each frame, each here or on another Mac, those on the same Mac sharing
        // one connection to it.
        var clients: [String: SweepWorkerClient] = [:]
        defer { for client in clients.values { client.close() } }
        var feeds: [Feed] = []
        defer { if !finished { for feed in feeds { feed.consumer.cancel() } } }
        let consumerScene = FragmentScene(inputs.scenario)
        var kinds: [(name: String, kind: ConsumerKind)] = []
        if injected == nil, let spec = options.fragments {
            kinds.append(("fragments", .fragments(spec, consumerScene, live: false)))
        }
        if let spec = options.thermal {
            kinds.append(("thermal", .thermal(spec, consumerScene, live: false)))
        }
        if let spec = options.groundShock {
            kinds.append(
                (
                    "ground",
                    .groundShock(
                        spec.settingHalfSpace(from: inputs.scenario).settingOrigin(from: inputs.scenario),
                        live: false)
                ))
        }
        if let injected {
            feeds.append(Feed(injected, place: injected is RemoteFrameConsumer ? "on a worker" : "here"))
        }
        let costKey = ConsumerCostStore.key(inputs, frameInterval: interval)
        var costs = costKey.flatMap { store?.costs(for: $0) } ?? ConsumerCosts()
        var places = Dictionary(uniqueKeysWithValues: kinds.map { ($0.name, options.place($0.name)) })
        if places.values.contains("auto") {
            let plan = try await placeByCost(
                kinds, places: places, workers: options.workers, inputs: inputs, costs: &costs,
                clients: &clients, probeTimeout: probeTimeout, connect: connect)
            places = plan.places
            streams.append(plan.line)
        }
        for (name, kind) in kinds {
            let place = places[name] ?? "local"
            if place == "local" {
                feeds.append(Feed(LocalFrameConsumer(kind), place: "here", name: name, site: place))
            } else {
                if clients[place] == nil { clients[place] = try await connect(place) }
                // Should that Mac fail, the model carries on here from the frames kept.
                feeds.append(
                    Feed(
                        try ResilientFrameConsumer(client: clients[place]!, kind: kind, ownsClient: false),
                        place: "on \(place)", name: name, site: place))
            }
        }
        // Macs probed but given no model are let go.
        for (host, client) in clients where !places.values.contains(host) {
            client.close()
            clients[host] = nil
        }
        let fragmentFeed = feeds.first { if case .fragments = $0.consumer.kind { true } else { false } }
        let streamStart = ContinuousClock.now
        if !feeds.isEmpty {
            // A consumer may fall up to four frames behind; then the run waits for it.
            model.holdBatches = {
                var hold = false
                for feed in feeds {
                    let behind = feed.consumer.sent - 1 - feed.consumer.report.frame > consumerLag
                    if behind, feed.heldSince == nil { feed.heldSince = .now }
                    if !behind, let since = feed.heldSince {
                        feed.held += since.duration(to: .now)
                        feed.heldSince = nil
                    }
                    hold = hold || behind
                }
                return hold
            }
        }
        if let paused {
            // Held between batches while paused, as for a consumer behind: the steps are the same.
            let consumers = model.holdBatches
            model.holdBatches = {
                let behind = consumers?() ?? false
                return paused() || behind
            }
        }
        if framed, fragmentFeed != nil || options.thermal != nil || viewRequest != nil {
            // The GPU cuts out what a frame's consumers need at the end of the batch that lands on
            // it, as `onSample` will ask for it, rather than the CPU while the GPU waits.
            model.prepareBatch = { solver, limit in
                let index = (limit / interval).rounded()
                guard abs(limit - index * interval) < 1e-6 else {
                    solver.frameRequest = FrameRequest()
                    return
                }
                var request = FrameRequest(thermal: options.thermal)
                if let consumer = fragmentFeed?.consumer {
                    let frame = Int(index)
                    let basis = consumer.report(after: max(frame - consumerLag - 1, -1)) ?? consumer.report
                    let region = basis.region(
                        for: frame, interval: interval, domain: inputs.scenario.domainSize,
                        cellSize: solver.grid.cellSize)
                    request.airSlice = AirSliceRequest(region: region.box, stride: region.stride)
                }
                if let wanted = viewRequest?(solver) {
                    request.airSlice = request.airSlice ?? wanted.airSlice
                    request.viewField = wanted.viewField
                }
                solver.frameRequest = request
            }
        }
        var handOver: CloudHandOver?
        let end = inputs.settings.duration
        var lastView: Int?
        if framed || options.cloud != nil {
            var frame = 0
            var started = false
            model.onSample = { solver in
                if let spec = options.cloud, solver.time >= end - 1e-9 {
                    handOver = solver.cloudHandOver(hotterThan: spec.handOverTemperature)
                    handOver?.chargeMass = Double(
                        ([inputs.scenario.charge] + (inputs.scenario.additionalCharges ?? [])).reduce(0) {
                            $0 + $1.mass
                        })
                }
                guard framed else { return }
                // The last sample, at the end of the run, can fall between frames.
                let index = (solver.time / interval).rounded()
                if let view {
                    if solver.time >= end - 1e-9 {
                        // Sent once the run has finished (below).
                        lastView = Int(index)
                    } else if abs(solver.time - index * interval) < 1e-6 {
                        view(solver, Int(index), false) { model.sceneOverlay(solver) }
                    }
                }
                if !started {
                    started = true
                    // A mapped start's clock starts at its solution's time: the frames before it are
                    // the structure at rest, the fireball from the one-dimensional solution and the
                    // air as it is then, no volumes.
                    let first = max(Int((solver.time / interval - 1e-6).rounded(.up)), 0)
                    if first > 0 {
                        do {
                            try sendFramesBefore(
                                first, solver: solver, interval: interval, scene: scene, feeds: feeds,
                                scenario: inputs.scenario)
                        } catch {
                            exportError = error
                        }
                    }
                    frame = first
                }
                guard exportError == nil, abs(solver.time - index * interval) < 1e-6, Int(index) == frame
                else {
                    return
                }
                defer { frame += 1 }
                do {
                    var volume: String?
                    if let folder = options.vdb {
                        let file = folder.appending(path: String(format: "blast.%04d.vdb", frame))
                        try OpenVDBWriter.write(
                            solver.volumeGrids(fields: options.vdbFields), to: file, metadata: volumeMetadata)
                        volume = options.usd.map { assetPath(of: file, from: $0) }
                    }
                    try scene?.append(solver.structureSurface(), volume: volume)
                    for feed in feeds {
                        let start = ContinuousClock.now
                        switch feed.consumer.kind {
                        case .fragments:
                            // From the report `lag` frames back, always in by now, so that the air
                            // sent, and the result, do not depend on how the two sides keep time.
                            let basis =
                                feed.consumer.report(after: max(frame - consumerLag - 1, -1))
                                ?? feed.consumer.report
                            let region = basis.region(
                                for: frame, interval: interval, domain: inputs.scenario.domainSize,
                                cellSize: solver.grid.cellSize)
                            feed.consumer.send(
                                .air(solver.airSlice(region: region.box, stride: region.stride)))
                        case .thermal(let spec, _, _):
                            feed.consumer.send(
                                .fireball(solver.fireball(for: spec)))
                        case .groundShock(let spec, _):
                            let region = spec.region(cellSize: solver.grid.cellSize)
                            feed.consumer.send(
                                .ground(solver.groundSlice(low: region.low, high: region.high)))
                        }
                        feed.cost += start.duration(to: .now)
                    }
                } catch {
                    exportError = error
                }
            }
        }
        model.run()
        var reported = ContinuousClock.now
        try await waitUntil(model) {
            if let progress, ContinuousClock.now - reported > .milliseconds(500) {
                reported = .now
                progress(min(model.time / model.duration, 1))
            }
            return !model.isRunning && !model.hasPendingGPUWork
        }
        if options.asApp {
            // Kept as the app keeps a run: once the models fed alongside have caught up.
            try await waitUntil(model) { model.companionsCaughtUp }
        }
        if let view, let lastView, let solver = model.solver {
            view(solver, lastView, true) { model.sceneOverlay(solver) }
        }
        if let exportError { throw exportError }
        try model.keepRun(named: name)
        let run = model.savedRuns.last!
        let running = streamStart.duration(to: .now)
        var fragments: FragmentResult?
        var thermalResult: ThermalResult?
        var groundResult: GroundShockResult?
        for feed in feeds {
            switch try await feed.consumer.finish(frameInterval: interval) {
            case .fragments(let result): fragments = result
            case .thermal(let result): thermalResult = result
            case .groundShock(var result):
                // What feeding it cost the run.
                result.seconds = feed.cost.seconds
                result.place(on: inputs.scenario.terrain)
                groundResult = result
            }
            let consumer = feed.consumer
            let name = consumer.kind.name.prefix(1).uppercased() + consumer.kind.name.dropFirst()
            streams.append(
                String(
                    format:
                        "%@ %@: %d frames, %.1f MB (%.0f MB/s), %.2f ms a frame to feed and %.2f ms to run; the run waited %.2f s of %.2f s for it",
                    name, feed.place, consumer.sent, Double(consumer.bytes) / 1e6,
                    Double(consumer.bytes) / 1e6 / max(running.seconds, 1e-9),
                    1000 * feed.cost.seconds / Double(max(consumer.sent, 1)),
                    1000 * consumer.seconds / Double(max(consumer.sent, 1)), feed.held.seconds,
                    running.seconds)
                    + ((consumer as? LocalFrameConsumer)?.gpuSeconds.map {
                        String(
                            format: "; %.2f ms a frame of this Mac's GPU",
                            1000 * $0 / Double(max(consumer.sent, 1)))
                    } ?? "")
                    + ((consumer as? ResilientFrameConsumer)?.fallback.map {
                        "; here after frame \($0.frame + 1), that Mac having failed: \($0.reason)"
                    } ?? ""))
        }
        if let store, let costKey, !feeds.isEmpty {
            record(feeds, running: running.seconds, thermal: thermalResult, into: &costs)
            store.record(costs, for: costKey)
        }
        if let fragments {
            let edges = fragments.masses.map { cbrt($0 / (options.fragments?.fragmentDensity ?? 7850)) }
            let count = fragments.fragmentCount
            scene?.addPoints(
                "Fragments", frames: fragments.frames.map { Array($0.prefix(count)) }, widths: edges,
                colour: SIMD3(0.15, 0.15, 0.17))
            let tracers = (fragments.frames.first?.count ?? count) - count
            if tracers > 0 {
                scene?.addPoints(
                    "Tracers", frames: fragments.frames.map { Array($0.dropFirst(count)) },
                    widths: [Float](repeating: 0.1, count: tracers), colour: SIMD3(0.9, 0.9, 0.95))
            }
            if let hazard = fragments.hazard { scene?.addHazard(hazard, name: "FragmentHazard") }
        }
        if let thermalResult {
            let spacing = min(
                thermalResult.spec.surfaceSpacing,
                thermalResult.spec.groundSpacing(over: inputs.scenario.domainSize))
            scene?.addPoints(
                "Thermal", frames: [thermalResult.receivers.map(\.position)],
                widths: [Float](repeating: spacing / 2, count: thermalResult.receivers.count),
                colour: SIMD3(0.95, 0.55, 0.2),
                values: [
                    ("fluence", thermalResult.fluence.map { $0 / 1000 }),
                    ("peakIrradiance", thermalResult.peakIrradiance.map { $0 / 1000 }),
                ]
                    + (thermalResult.heating.map { heating in
                        [
                            ("peakSurfaceTemperature", heating.peakTemperature),
                            ("ignition", heating.ignition.map(Float.init)),
                        ]
                    } ?? []))
        }
        if let groundResult, let spec = options.groundShock {
            scene?.addGroundShock(groundResult, spec: spec)
        }
        var cloud: CloudResult?
        if let spec = options.cloud {
            guard let handOver else {
                throw ProjectFileError.invalid("The run ended before the cloud's hand-over.")
            }
            let result = CloudResult(spec: spec, handOver: handOver)
            scene?.addCloud(result.frames(), secondsPerFrame: spec.frameInterval)
            cloud = result
        }
        // The blast's hazards: the safety standards' distances, the minimum safe distance (with the
        // fragments' hazard, when flown) and the injury at standing height over the run.
        model.setFragmentHazard(fragments?.hazard)
        streams += model.firingNotes
        // The structures' rubble flown on to land, while the scene can still take its ring.
        let debris = model.debrisResult()
        if let debris { scene?.addHazard(debris.hazard, name: "DebrisHazard") }
        scene?.addCraters(inputs.settings.craters(over: inputs.scenario))
        try scene?.finish()
        finished = true
        // The project's own inputs, with the new run among its saved ones.
        document.savedRuns = model.savedRuns
        let envelopeData = try options.envelopeResults.map { _ in try model.envelopeResultsData() }
        let historyData = try options.envelopeHistories.map { _ in try model.envelopeHistoriesData() }
        if let url = options.envelopeDamage {
            model.fragmentStrikes = fragments?.impacts.filter { $0.penetration != nil }
            model.refreshEnvelopeDamage()
            try model.envelopeDamageData().write(to: url, options: .withoutOverwriting)
            streams += model.envelopeDamage.map { building in
                let name = inputs.scenario.object(id: building.id)?.name ?? "Building"
                return "\(name): " + EnvelopeDamageSection.summary(building)
            }
            // What the failed components throw, for the hazards (and the minimum safe distance).
            model.refreshEnvelopeDebris()
        }
        if let debris {
            streams.append(debris.summary)
            if let url = options.debrisResults {
                try JSONEncoder().encode(WithStanding(debris, standing[.structuralDamage])).write(
                    to: url, options: .withoutOverwriting)
            }
        }
        return (
            run, document, fragments, streams, thermalResult, cloud, groundResult, envelopeData,
            model.blastGPUSeconds, standing, historyData, model.blastHazardSummary
        )
    }

    /// A consumer the run feeds each frame, where it runs, and what it has cost the run: the time
    /// spent cutting out and handing over its frames, and waiting for it to catch up.
    @MainActor final class Feed {
        let consumer: any FrameConsumer
        let place: String
        /// The model's name as `--consumer` gives it, and where it runs: "local" or a host; nil
        /// for one handed to the run.
        let name: String?
        let site: String?
        var cost = Duration.zero
        var held = Duration.zero
        var heldSince: ContinuousClock.Instant?

        init(_ consumer: any FrameConsumer, place: String, name: String? = nil, site: String? = nil) {
            self.consumer = consumer
            self.place = place
            self.name = name
            self.site = site
        }
    }

    /// Places each model `places` leaves to `auto` by cost, among this Mac and `workers`: each
    /// Mac connected to (one that fails to connect is left out) and the thermal radiation probed
    /// on each, then `ConsumerPlacement`'s plan. Returns where each model goes and a line saying
    /// so.
    private static func placeByCost(
        _ kinds: [(name: String, kind: ConsumerKind)], places: [String: String], workers: [String],
        inputs: SimulationInputs, costs: inout ConsumerCosts, clients: inout [String: SweepWorkerClient],
        probeTimeout: Duration?, connect: (String) async throws -> SweepWorkerClient
    ) async throws -> (places: [String: String], line: String) {
        var unreachable: [String] = []
        for host in workers where clients[host] == nil {
            do {
                clients[host] = try await connect(host)
            } catch {
                unreachable.append(host)
            }
        }
        let hosts = workers.filter { clients[$0] != nil }
        for (name, kind) in kinds where places[name] == "auto" {
            await ConsumerProbe.probe(
                name, kind: kind, inputs: inputs, workers: hosts.map { ($0, clients[$0]!) }, into: &costs,
                timeout: probeTimeout)
        }
        let choices = places.mapValues { $0 == "auto" ? ["local"] + hosts : [$0] }
        let plan = ConsumerPlacement.plan(
            choices, kinds: Dictionary(uniqueKeysWithValues: kinds.map { ($0.name, $0.kind) }), costs: costs)
        let parts = kinds.filter { places[$0.name] == "auto" }.map { name, _ in
            let place = plan.places[name] ?? "local"
            let seconds = costs.models[name].flatMap { $0.seconds[place] }
            return "\(name) \(place == "local" ? "here" : "on \(place)")"
                + (seconds.map { String(format: " (%.1f ms a frame)", 1000 * $0) } ?? "")
        }
        let line =
            "Placed by cost: " + parts.joined(separator: ", ")
            + (costs.frameSeconds.map {
                String(format: "; the blast's last run took %.1f ms a frame", 1000 * $0)
            } ?? "; no run of these inputs measured yet")
            + String(format: "; estimated %.1f ms a frame", 1000 * plan.frameSeconds)
            + (unreachable.isEmpty ? "" : "; could not reach " + unreachable.joined(separator: ", "))
        return (plan.places, line)
    }

    /// What `feeds` cost over a run of `running` seconds, into `costs`: each model's seconds a
    /// frame where it ran, and the blast's own, less the time the run waited for models and the
    /// time of those here sharing its GPU.
    private static func record(
        _ feeds: [Feed], running: Double, thermal: ThermalResult?, into costs: inout ConsumerCosts
    ) {
        let frames = feeds.map(\.consumer.sent).max() ?? 0
        guard frames > 0 else { return }
        var blast = running - (feeds.map(\.held.seconds).max() ?? 0)
        for feed in feeds {
            guard let name = feed.name, let site = feed.site else { continue }
            let consumer = feed.consumer
            // A model that fell back here measured part of the run on each Mac.
            guard (consumer as? ResilientFrameConsumer)?.fallback == nil, consumer.sent > 0 else { continue }
            let seconds = consumer.seconds / Double(consumer.sent)
            let gpu = (consumer as? LocalFrameConsumer)?.gpuSeconds.map { $0 > 0 }
            costs.measured(name, kind: consumer.kind, place: site, seconds: seconds, usesGPU: gpu)
            if site == "local", gpu == true { blast -= consumer.seconds }
        }
        costs.frameSeconds = max(blast, 0) / Double(frames)
        if let largest = thermal?.fireball.map(\.radius).max(), largest > 0 { costs.fireballRadius = largest }
    }

    /// How many frames a consumer may fall behind before the run waits for it.
    static let consumerLag = 4

    /// `file` as the USD file at `scene` should name it: relative where it lies beside or below it.
    nonisolated static func assetPath(of file: URL, from scene: URL) -> String {
        let base = scene.deletingLastPathComponent().standardizedFileURL.path(percentEncoded: false)
        let path = file.standardizedFileURL.path(percentEncoded: false)
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return path.hasPrefix(prefix) ? "./" + path.dropFirst(prefix.count) : path
    }

    /// The frames `0..<count` that fall before a mapped start's clock: the structure at rest into
    /// the scene, without volumes; the thermal radiation's fireball and the ground shock's air from
    /// the one-dimensional solution (no fireball at detonation); the fragments' air as it is at
    /// the start.
    @MainActor
    static func sendFramesBefore(
        _ count: Int, solver: BlastSolver, interval: Double, scene: USDSceneWriter?, feeds: [Feed],
        scenario: Scenario
    ) throws {
        let times = (0..<count).map { Double($0) * interval }
        var early: [Int: FireballFrame] = [:]
        for feed in feeds {
            if case .thermal(let spec, _, _) = feed.consumer.kind {
                for frame in solver.earlyFireballFrames(for: spec, at: times) {
                    early[Int((frame.time / interval).rounded())] = frame
                }
            }
        }
        var ground: [Int: [GroundSlice]] = [:]
        for (n, feed) in feeds.enumerated() {
            if case .groundShock(let spec, _) = feed.consumer.kind {
                let region = spec.region(cellSize: solver.grid.cellSize)
                ground[n] = solver.earlyGroundSlices(low: region.low, high: region.high, at: times)
            }
        }
        for k in 0..<count {
            try scene?.append(solver.structureSurface(), volume: nil)
            for (n, feed) in feeds.enumerated() {
                let start = ContinuousClock.now
                switch feed.consumer.kind {
                case .fragments:
                    let region = feed.consumer.report.region(
                        for: k, interval: interval, domain: scenario.domainSize,
                        cellSize: solver.grid.cellSize)
                    feed.consumer.send(.air(solver.airSlice(region: region.box, stride: region.stride)))
                case .thermal:
                    feed.consumer.send(
                        .fireball(
                            early[k]
                                ?? FireballFrame(
                                    time: times[k], volume: 0, centre: .zero, temperature: 0, hottest: 0)))
                case .groundShock(let spec, _):
                    if let early = ground[n]?.first(where: { abs($0.time - times[k]) < 1e-9 }) {
                        feed.consumer.send(.ground(early))
                    } else {
                        let region = spec.region(cellSize: solver.grid.cellSize)
                        feed.consumer.send(.ground(solver.groundSlice(low: region.low, high: region.high)))
                    }
                }
                feed.cost += start.duration(to: .now)
            }
        }
    }

    private static func waitUntil(_ model: SimulationModel, _ condition: () -> Bool) async throws {
        while !condition() {
            if let error = model.errorMessage { throw ProjectFileError.invalid(error) }
            if Task.isCancelled {
                if model.isRunning { model.toggleRun() }
                throw CancellationError()
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        if let error = model.errorMessage { throw ProjectFileError.invalid(error) }
    }

    /// `blastGPUSeconds`, if given, is the GPU's time on the blast's batches.
    nonisolated static func summary(
        _ run: SavedSimulationRun, wallSeconds: Double, blastGPUSeconds: Double? = nil
    ) -> String {
        func format(_ value: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", value) }
        var lines = [
            "\(run.name): \(run.scenario.name), \(run.settings.gridName) grid, "
                + run.scenario.sourceDescription,
            "\(run.stepCount) steps to \(format(run.elapsedTime * 1000, 1)) ms on \(run.deviceName), "
                + "in \(format(wallSeconds, 1)) s"
                + (blastGPUSeconds.map { ", \(format($0, 1)) s of them the GPU's on the blast" } ?? ""),
        ]
        for gauge in run.gauges {
            lines.append("  \(gauge.key.name): peak \(format(gauge.peak, 1)) kPa")
        }
        if let structure = run.structure {
            lines.append(
                "  Structure: largest deflection \(format(structure.peak, 1)) mm, "
                    + "\(format(structure.failedFraction * 100, 1))% of elements failed")
        }
        for crater in run.settings.craters(over: run.scenario) {
            lines.append("  " + crater.summary)
        }
        return lines.joined(separator: "\n")
    }

    /// The surrogate's first look at the envelope buildings, as written by `--surrogate`.
    struct FirstLook: Encodable {
        /// Always true: an estimate, not a run.
        var estimate = true
        var method: String
        var fittedTo: String
        var standing: [String]
        var components: Int
        /// Components outside the distances the estimate was fitted over, their loads extrapolated.
        var outsideFit: Int
        var seconds: Double
        var buildings: [EnvelopeBuildingDamage]
        /// Each map building side's glass chances, and what they were drawn over.
        var glass: [FacadeLoadSurrogate.SideGlass]
        var glassDrawnOver: String
        /// Each building's walls' and roof's chances, drawn over the same (and its walls' strength).
        var walls: [FacadeLoadSurrogate.StructureChance]
    }

    /// The first look at the project's envelope buildings (as `--resolution` and `--mass` change
    /// the inputs), written to `url`; its lines.
    static func firstLook(_ options: Options, to url: URL) throws -> [String] {
        let document = try ProjectDocument.read(from: options.project)
        let inputs = try inputs(for: document, options: options)
        let scenario = inputs.scenario
        guard !scenario.envelopeObjects.isEmpty else {
            throw ProjectFileError.invalid("--surrogate needs envelope buildings.")
        }
        let cellSize = Resolution(rawValue: inputs.settings.resolution)!.cellSize
        let terms = options.surrogateTerms
        let estimate = FacadeLoadSurrogate.estimate(
            scene: scenario, cellSize: cellSize, coefficients: terms.coefficients)
        let (buildings, damageS, _) = FacadeLoadSurrogate.damage(
            estimate, constructions: { scenario.envelopeConstruction(for: $0) })
        var uncertainty = FacadeLoadSurrogate.Uncertainty(
            yieldLogSD: log(options.surrogateYieldWithin) / 1.645, loadScatter: terms.loadScatter)
        var drawnOver = String(
            format: "yield within ×%.2f nine times in ten, glass strength, the estimate's scatter",
            options.surrogateYieldWithin)
        if let url = options.surrogateYields {
            let lines = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
            uncertainty.masses = lines.dropFirst().compactMap { line in
                line.split(separator: ",").first.flatMap { Double($0) }.map { pow(10, $0) }
            }
            guard !uncertainty.masses.isEmpty else {
                throw ProjectFileError.invalid("No masses (log10 kg, first column) in \(url.path).")
            }
            drawnOver = "yields from \(url.lastPathComponent), glass strength, the estimate's scatter"
        }
        let (glass, glassS) = FacadeLoadSurrogate.glassProbabilities(
            scene: scenario, cellSize: cellSize, uncertainty: uncertainty, coefficients: terms.coefficients)
        let (walls, wallsS) = FacadeLoadSurrogate.structureProbabilities(
            estimate, mass: Double(scenario.charge.mass), cellSize: cellSize,
            constructions: { scenario.envelopeConstruction(for: $0) }, uncertainty: uncertainty,
            coefficients: terms.coefficients)
        let look = FirstLook(
            method: FacadeLoadSurrogate.method, fittedTo: terms.coefficients.fittedTo,
            standing: FacadeLoadSurrogate.standing + FacadeLoadSurrogate.glassStanding
                + FacadeLoadSurrogate.structureStanding,
            components: estimate.loads.count, outsideFit: estimate.outsideFit,
            seconds: estimate.seconds + damageS + glassS + wallsS, buildings: buildings,
            glass: glass, glassDrawnOver: drawnOver, walls: walls)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(look).write(to: url, options: .withoutOverwriting)
        var lines = [
            String(
                format: "Quick estimate, not a run: %d components of %d buildings in %.1f s",
                estimate.loads.count, buildings.count, look.seconds)
        ]
        if estimate.outsideFit > 0 {
            lines.append(
                "  \(estimate.outsideFit) components lie outside the distances it was fitted over: their loads are extrapolated."
            )
        }
        if estimate.outsideCells > 0 {
            lines.append(
                "  \(estimate.outsideCells) components are judged on cells finer or coarser, for this charge, than those it was fitted over: their loads are extrapolated."
            )
        }
        lines += buildings.map { building in
            let name = scenario.object(id: building.id)?.name ?? "Building"
            return "  \(name): " + EnvelopeDamageSection.summary(building)
        }
        if !glass.isEmpty {
            let some = glass.map(\.someBroken).reduce(0, +) / Double(glass.count)
            let blown = glass.map(\.blownOut).reduce(0, +) / Double(glass.count)
            lines.append(
                String(
                    format:
                        "  Glass chances of %d building sides (%@): some broken %.2f, blown out %.2f on average",
                    glass.count, drawnOver, some, blown))
        }
        if !walls.isEmpty {
            let damaged = walls.map(\.wallsModerate).reduce(0, +)
            let roofs = walls.map(\.roofModerate).reduce(0, +)
            lines.append(
                String(
                    format:
                        "  Walls and roofs of %d buildings: %.1f expected with walls damaged, %.1f with the roof damaged (moderate or worse)",
                    walls.count, damaged, roofs))
        }
        lines +=
            (FacadeLoadSurrogate.standing + FacadeLoadSurrogate.glassStanding
            + FacadeLoadSurrogate.structureStanding).map { "  " + $0 }
        return lines
    }

    /// The advice for `target` on the project's inputs (as `--resolution` and `--mass` change
    /// them), in lines: what was chosen and why, what could not be met, and the candidates nearest it.
    nonisolated static func advise(_ options: Options, target: AdvisorTarget) throws -> [String] {
        let document = try ProjectDocument.read(from: options.project)
        let inputs = try inputs(for: document, options: options)
        let memory = Int(
            min(MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 16 << 30, UInt64(Int.max))
                / 10 * 7)
        let advice = inputs.advice(for: target, memory: memory, elsewhere: AdvisorMachine.workers)
        var lines = [advice.summary]
        lines += advice.unmet.map { "  " + $0 }
        if let note = inputs.structuralMeshNote { lines.append("  " + note) }
        let factor = RunCostStore.standard.factor
        func describe(_ candidate: AdvisorCandidate) -> String {
            var parts = AdvisorQuantity.allCases.compactMap { quantity in
                candidate.error[quantity].map { String(format: "%@ %.0f%%", quantity.rawValue, $0 * 100) }
            }
            parts.append(
                String(
                    format: "%.1fM cells, %.1f GB", Double(candidate.cost.cells) / 1e6,
                    Double(candidate.cost.memory) / 1e9))
            parts.append(
                RunAdvisor.duration(candidate.cost.seconds)
                    + (factor.map { ", " + RunAdvisor.duration(candidate.cost.seconds * $0) + " here lately" }
                        ?? ""))
            return candidate.setting.summary + ": " + parts.joined(separator: "; ")
        }
        if let chosen = advice.chosen {
            lines.append("  Chosen: " + describe(chosen))
            for quantity in AdvisorQuantity.allCases {
                if chosen.error[quantity] != nil, let reason = chosen.unbanded[quantity] {
                    lines.append("  Not counted in \(quantity.title): \(reason).")
                }
            }
        }
        let current = inputs.settings.advisorSetting
        if let now = advice.candidates.first(where: { $0.setting == current }) {
            lines.append("  Now: " + describe(now))
        }
        if let note = advice.standInNote { lines.append("  " + note) }
        // The cheapest that do better on the target, for comparison.
        let better = advice.candidates.filter { candidate in
            guard candidate.setting != advice.chosen?.setting else { return false }
            switch target {
            case .fidelity(let quantity, _):
                return (candidate.error[quantity] ?? .infinity)
                    < (advice.chosen?.error[quantity] ?? .infinity)
            case .seconds: return candidate.cost.seconds < (advice.chosen?.cost.seconds ?? 0)
            }
        }.prefix(3)
        for candidate in better { lines.append("  Also: " + describe(candidate)) }
        return lines
    }

    /// The command's entry point; returns the process's exit status.
    static func main(_ arguments: [String]) async -> Int32 {
        if arguments.contains("--help") || arguments.contains("-h") {
            print(usage)
            return 0
        }
        let options: Options
        do {
            options = try Options.parse(arguments)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n\n\(usage)\n".utf8))
            return 2
        }
        if let url = options.surrogate {
            do {
                for line in try firstLook(options, to: url) { print(line) }
                return 0
            } catch {
                FileHandle.standardError.write(
                    Data("First look failed: \(error.localizedDescription)\n".utf8))
                return 1
            }
        }
        if let target = options.advise {
            do {
                for line in try advise(options, target: target) { print(line) }
                return 0
            } catch {
                FileHandle.standardError.write(Data("Advice failed: \(error.localizedDescription)\n".utf8))
                return 1
            }
        }
        let start = ContinuousClock.now
        do {
            let result = try await execute(options, costs: .standard)
            let wall = start.duration(to: .now)
            let wallSeconds = Double(wall.components.seconds) + Double(wall.components.attoseconds) * 1e-18
            // How this run compared with the cost model, for the advisor to scale by.
            RunCostStore.standard.record(
                estimate: result.run.settings.costEstimate(result.run.scenario).seconds, measured: wallSeconds
            )
            print(summary(result.run, wallSeconds: wallSeconds, blastGPUSeconds: result.blastGPUSeconds))
            if let fragments = result.fragments { print("  " + fragments.summary) }
            for stream in result.streams { print("  " + stream) }
            for line in result.hazards { print("  Hazards: " + line) }
            for line in result.thermal?.summary ?? [] { print("  " + line) }
            for line in result.cloud?.summary ?? [] { print("  " + line) }
            if let ground = result.ground { print("  " + ground.summary) }
            for line in result.standing.lines { print(line) }
            return 0
        } catch {
            FileHandle.standardError.write(Data("Run failed: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }
}

/// `value`'s JSON with the standing of its results beside its own keys.
struct WithStanding<Value: Encodable>: Encodable {
    var value: Value
    var standing: ResultStanding?

    init(_ value: Value, _ standing: ResultStanding?) {
        self.value = value
        self.standing = standing
    }

    private enum Key: String, CodingKey { case standing }

    func encode(to encoder: any Encoder) throws {
        try value.encode(to: encoder)
        var container = encoder.container(keyedBy: Key.self)
        try container.encodeIfPresent(standing, forKey: .standing)
    }
}

extension Duration {
    fileprivate var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) * 1e-18
    }
}
