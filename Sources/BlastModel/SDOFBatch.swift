import Foundation

/// SDOF responses answered as a batch, by an engine other than this CPU's integrator: the GPU's
/// (`SDOFBatchGPU` in BlastCore), which takes every component's single degree of freedom at
/// once, a thread each, in float. Opt-in, off by default: an engine is used only once one is
/// installed (`engine`), which BlastCore does when `BOMBCAD_SDOF_GPU=1` is in the environment.
/// With none installed, nothing here runs and every response is `SDOFSystem.response`'s, as
/// before.
///
/// A judgement (`EnvelopeDamageAssessment.assess(loads:)`) asks for its responses one at a time,
/// deep in branches that depend on the construction. So `judged` runs it twice: once collecting
/// the systems and loads it asks for, each answered by a response at rest and the result thrown
/// away (`SDOFResponseMemo.collect`); then the batch answers them all; then the judgement again,
/// its responses read from the memo the batch filled. Where what it asks for depends on earlier
/// answers, it collects again, a few rounds at most; whatever is still unanswered then, or the
/// engine did not answer, is integrated on the CPU as before, so the result is always a whole
/// judgement. Only the responses come from the engine: everything else is the CPU's, as without
/// it.
///
/// What it changes: the engine's responses are in float where the CPU's are in double, so its
/// deflections and times differ in the last digits, and a component near a threshold (a pane's
/// glass at its strength, a wall at 10° of rotation) can fall the other side of it. That is why it
/// is opt-in; `SDOFBatchGPUTests` measures the difference. What it costs: the judgement's work
/// other than the integration twice over (the stand-ins make the first run cheap otherwise).
public enum SDOFBatch {
    /// One system and load, as `SDOFSystem.response(pressures:step:tail:watch:)` takes them.
    public struct Job: Sendable {
        public var system: SDOFSystem
        public var pressures: [Double]
        public var step: Double
        public var tail: Double
        public var watch: Double?

        public init(
            system: SDOFSystem, pressures: [Double], step: Double, tail: Double = 3, watch: Double? = nil
        ) {
            self.system = system
            self.pressures = pressures
            self.step = step
            self.tail = tail
            self.watch = watch
        }

        /// How the CPU's integrator steps it: the engine takes the same steps.
        package var stepping: SDOFSystem.Stepping {
            system.stepping(bins: pressures.count, step: step, tail: tail)
        }
    }

    /// Answers jobs in a batch.
    public protocol Engine: AnyObject, Sendable {
        /// The responses to `jobs`, in their order; nil for any it does not answer, which the CPU
        /// then integrates.
        func responses(_ jobs: [Job]) -> [SDOFResponse?]
        /// What it is, for a status line ("GPU").
        var label: String { get }
    }

    /// What the last batch did: jobs asked, answered by the engine, and its wall time, s.
    public struct Report: Sendable {
        public var jobs = 0
        public var answered = 0
        public var engineSeconds = 0.0
        public var collectSeconds = 0.0
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var installed: (any Engine)?
    nonisolated(unsafe) private static var last = Report()

    /// The engine judgements use, if any. Nil (the default) keeps every response on the CPU.
    public static var engine: (any Engine)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return installed
        }
        set {
            lock.lock()
            installed = newValue
            lock.unlock()
        }
    }

    /// Whether `BOMBCAD_SDOF_GPU` asks for the GPU's batch (set and not "0").
    public static var isRequested: Bool {
        guard let value = ProcessInfo.processInfo.environment["BOMBCAD_SDOF_GPU"] else { return false }
        return !value.isEmpty && value != "0"
    }

    /// The last batch's report.
    public static var lastReport: Report {
        lock.lock()
        defer { lock.unlock() }
        return last
    }

    /// The most rounds `judged` collects in before leaving what is left to the CPU.
    static let rounds = 4

    /// `body`'s result with the SDOF responses it asks for answered by `engine` where one is
    /// installed (see the type's comment), else simply `body()`. With an engine, `body` runs
    /// until a run asks for no response not yet answered, whose result is then `body`'s own: twice
    /// where what it asks for does not depend on the answers (a judgement), more where it does
    /// (a screening pass, then the draws for what it let through), at most `rounds` times
    /// collecting and once more with the CPU integrating what is left. So `body` must give the same
    /// result for the same responses: no random draws other than seeded ones, no side effects.
    /// Inside another `judged`'s collecting run, `body` runs once, its keys collected with the
    /// outer's.
    public static func judged<T>(_ body: () -> T) -> T {
        judged(by: engineHere ?? engine, body)
    }

    /// An engine for the work of this task (or thread) alone, in place of `engine`: for tests,
    /// which run beside each other and must not change each other's judgements.
    @TaskLocal public static var engineHere: (any Engine)?

    /// The same, with the engine given.
    public static func judged<T>(by engine: (any Engine)?, _ body: () -> T) -> T {
        guard let engine else { return body() }
        let outer = SDOFResponseMemo.active
        if outer?.isCollecting == true { return body() }
        // A memo of its own over the caller's: what the caller's remembers is used, the stand-ins
        // never reach it (another thread may be judging with it), and what this one learns goes
        // into it at the end.
        let memo = SDOFResponseMemo(parent: outer)
        defer { outer?.absorb(memo) }
        var report = Report()
        var refused = Set<SDOFResponseMemo.Key>()
        defer {
            lock.lock()
            last = report
            lock.unlock()
        }
        for _ in 0..<rounds {
            let started = Date()
            let (result, keys) = memo.collect(body)
            report.collectSeconds += Date().timeIntervalSince(started)
            if keys.isEmpty { return result }
            let asked = keys.filter { !refused.contains($0) }
            if asked.isEmpty { break }
            let answering = Date()
            let responses = engine.responses(
                asked.map {
                    Job(
                        system: $0.system, pressures: $0.pressures, step: $0.step, tail: $0.tail,
                        watch: $0.watch)
                })
            report.engineSeconds += Date().timeIntervalSince(answering)
            report.jobs += asked.count
            for (key, response) in zip(asked, responses) {
                if let response {
                    memo.store(key, response)
                    report.answered += 1
                } else {
                    refused.insert(key)
                }
            }
        }
        return SDOFResponseMemo.remembering(in: memo, body).0
    }

    /// The jobs `body` asks for, each once, judged on stand-ins (for tests and benches).
    public static func jobs(_ body: () -> Void) -> [Job] {
        SDOFResponseMemo().collect(body).1.map {
            Job(system: $0.system, pressures: $0.pressures, step: $0.step, tail: $0.tail, watch: $0.watch)
        }
    }

    /// The response `job`'s system gives on this CPU, in double: the reference.
    public static func reference(_ job: Job) -> SDOFResponse {
        job.system.integrate(pressures: job.pressures, step: job.step, tail: job.tail, watch: job.watch)
    }

    /// A response assembled from an engine's raw answer (`Raw`): the times from step counts, as the
    /// CPU's integrator measures them (`(n + 1) h`), and the equivalent stress from Brown's
    /// integral, in double.
    public static func response(_ job: Job, _ raw: Raw) -> SDOFResponse {
        let system = job.system
        let stepping = job.stepping
        let h = stepping.h
        func time(_ step: Int32) -> Double? { step < 0 ? nil : Double(Int(step) + 1) * h }
        var r = SDOFResponse(
            yieldDeflection: system.backbone[0].x,
            equivalentElasticDeflection: system.equivalentElasticDeflection, period: stepping.period)
        r.peakDeflection = Double(raw.peakDeflection)
        r.peakTime = time(raw.peakStep) ?? 0
        r.reboundDeflection = Double(raw.reboundDeflection)
        r.reboundTime = time(raw.reboundStep)
        if let at = time(raw.passedStep) {
            r.passedAt = at
            r.velocityPassing = Double(raw.velocityPassing)
        }
        r.residualDeflection = Double(raw.permanent)
        r.lowestAfterPeak = Double(raw.lowestAfterPeak)
        if let at = time(raw.lostStep) {
            r.lostResistanceAt = at
            r.velocityAtLoss = Double(raw.velocityAtLoss)
        }
        if system.brittle != nil {
            r.peakStress = Double(raw.peakStress)
            if let brittle = system.brittle, let n = brittle.fatigueExponent {
                // The kernel's integral is over the peak stress, not the strength (SDOFBatch.metal).
                r.equivalentStress =
                    Double(raw.peakStress) * pow(Double(raw.fatigue) / brittle.referenceDuration, 1 / n)
            }
        }
        if raw.stressAtBreakSet != 0 { r.stressAtBreak = Double(raw.stressAtBreak) }
        if raw.deflectionAtBreakSet != 0 { r.deflectionAtBreak = Double(raw.deflectionAtBreak) }
        r.crackedAt = time(raw.crackedStep)
        if raw.deflectionAtLossSet != 0 { r.deflectionAtLoss = Double(raw.deflectionAtLoss) }
        return r
    }

    /// One job as the kernel reads it. Layout matches `SDOFJob` in `SDOFBatch.metal`.
    public struct KernelJob: Sendable {
        public var massPerArea: Float = 0
        public var loadMassElastic: Float = 0
        public var loadMassPlastic: Float = 0
        public var reboundFactor: Float = 0
        public var damping: Float = 0
        public var h: Float = 0
        public var stiffness: Float = 0
        public var smallRotation: Float = 0
        public var watch: Float = 0
        public var strength: Float = 0
        public var referenceDuration: Float = 0
        public var fatigueExponent: Float = 0
        public var membraneStiffness: Float = 0
        public var membraneTension: Float = 0
        public var membraneSpan: Float = 0
        public var tearRatio: Float = 0
        public var plateauDeflection: Float = 0
        public var edgeCapacity: Float = 0
        public var flags: UInt32 = 0
        public var substeps: UInt32 = 0
        public var loaded: UInt32 = 0
        public var total: UInt32 = 0
        public var firstBin: UInt32 = 0
        public var firstBackbone: UInt32 = 0
        public var backboneCount: UInt32 = 0
        public var firstStress: UInt32 = 0
        public var stressCount: UInt32 = 0
        public var pad: UInt32 = 0
    }

    /// The flags of SDOFBatch.metal's jobs.
    enum Flag: UInt32 {
        case brittle = 1
        case membrane = 2
        case releases = 4
        case stressOrdered = 8
        case span = 16
        case watch = 32
        case edge = 64
        case fatigue = 128
    }

    /// Jobs as the kernel reads them: each job, all their pressures in one array and all their
    /// tables (backbones, then a brittle system's stresses) in another, in float; and which of the
    /// jobs given each is (a job the kernel cannot take, its steps past Int32, is left out).
    public struct Packed: Sendable {
        public var jobs: [KernelJob] = []
        public var bins: [Float] = []
        public var tables: [SIMD2<Float>] = []
        public var taken: [Int] = []

        public init(_ given: [Job]) {
            for (n, job) in given.enumerated() {
                guard let packed = pack(job) else { continue }
                jobs.append(packed)
                taken.append(n)
            }
        }

        mutating func pack(_ job: Job) -> KernelJob? {
            let system = job.system
            let stepping = job.stepping
            guard stepping.total < Int(Int32.max), !system.backbone.isEmpty,
                system.brittle.map({ !$0.stress.isEmpty }) ?? true
            else { return nil }
            var g = KernelJob()
            g.massPerArea = Float(system.massPerArea)
            g.loadMassElastic = Float(system.loadMassElastic)
            g.loadMassPlastic = Float(system.loadMassPlastic)
            g.reboundFactor = Float(system.reboundFactor)
            g.damping = Float(stepping.damping)
            g.h = Float(stepping.h)
            g.stiffness = Float(system.stiffness)
            var flags: UInt32 = 0
            if let span = system.span {
                flags |= Flag.span.rawValue
                g.smallRotation = Float(tan(2 * Double.pi / 180) * span / 2)
            }
            if let watch = job.watch {
                flags |= Flag.watch.rawValue
                g.watch = Float(watch)
            }
            if let brittle = system.brittle {
                flags |= Flag.brittle.rawValue
                g.strength = Float(brittle.strength)
                g.referenceDuration = Float(brittle.referenceDuration)
                if let n = brittle.fatigueExponent {
                    flags |= Flag.fatigue.rawValue
                    g.fatigueExponent = Float(n)
                }
                if SDOFSystem.isOrdered(brittle.stress) { flags |= Flag.stressOrdered.rawValue }
            }
            if let membrane = system.membrane {
                flags |= Flag.membrane.rawValue
                g.membraneStiffness = Float(
                    membrane.shape * membrane.tension / (membrane.span * membrane.span))
                g.membraneTension = Float(membrane.tension)
                g.membraneSpan = Float(membrane.span)
                g.tearRatio = Float(membrane.tearRatio)
                g.plateauDeflection = Float(membrane.plateauDeflection)
                if membrane.releasesOnRebound == true { flags |= Flag.releases.rawValue }
                if let edge = membrane.edgeCapacity {
                    flags |= Flag.edge.rawValue
                    g.edgeCapacity = Float(edge)
                }
            }
            g.flags = flags
            g.substeps = UInt32(stepping.substeps)
            g.loaded = UInt32(stepping.loaded)
            g.total = UInt32(stepping.total)
            g.firstBin = UInt32(bins.count)
            bins += job.pressures.map { Float($0) }
            g.firstBackbone = UInt32(tables.count)
            g.backboneCount = UInt32(system.backbone.count)
            tables += system.backbone.map { SIMD2<Float>(Float($0.x), Float($0.y)) }
            g.firstStress = UInt32(tables.count)
            if let stress = system.brittle?.stress {
                g.stressCount = UInt32(stress.count)
                tables += stress.map { SIMD2<Float>(Float($0.x), Float($0.y)) }
            }
            return g
        }
    }

    /// An engine's answer for one job, as `SDOFResult` in SDOFBatch.metal lays it out: deflections
    /// (m), velocities (m/s) and stresses (Pa) in float, times as the step at which they happened
    /// (−1 for never), and Brown's integral (s) over the peak stress (`peakStress`), not over the
    /// strength.
    public struct Raw: Sendable {
        public var peakDeflection: Float = 0
        public var reboundDeflection: Float = 0
        public var permanent: Float = 0
        public var lowestAfterPeak: Float = 0
        public var velocityPassing: Float = 0
        public var velocityAtLoss: Float = 0
        public var peakStress: Float = 0
        public var stressAtBreak: Float = 0
        public var deflectionAtBreak: Float = 0
        public var deflectionAtLoss: Float = 0
        public var fatigue: Float = 0
        public var pad: Float = 0
        public var peakStep: Int32 = -1
        public var reboundStep: Int32 = -1
        public var passedStep: Int32 = -1
        public var lostStep: Int32 = -1
        public var crackedStep: Int32 = -1
        /// 1 where `stressAtBreak`, `deflectionAtBreak` and `deflectionAtLoss` were set, else 0.
        public var stressAtBreakSet: Int32 = 0
        public var deflectionAtBreakSet: Int32 = 0
        public var deflectionAtLossSet: Int32 = 0

        public init() {}
    }
}
