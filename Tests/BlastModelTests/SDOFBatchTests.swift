import Foundation
import Testing
import simd

@testable import BlastModel

/// SDOF responses answered in a batch (`SDOFBatch`): a judgement whose responses come from an
/// engine is the judgement the CPU makes on the same responses, and the GPU kernel's own source,
/// run on this CPU in float (`Scripts/sdof_batch/host.cpp`), against the CPU's double.
@Suite("SDOF batch")
struct SDOFBatchTests {
    /// Answers each job as the CPU does, in double, leaving out those `refuses` picks.
    final class ReferenceEngine: SDOFBatch.Engine, @unchecked Sendable {
        let refuses: (Int) -> Bool
        private(set) var asked = 0
        private let lock = NSLock()
        init(refuses: @escaping (Int) -> Bool = { _ in false }) { self.refuses = refuses }
        var label: String { "CPU, as a batch" }
        func responses(_ jobs: [SDOFBatch.Job]) -> [SDOFResponse?] {
            lock.lock()
            asked += jobs.count
            lock.unlock()
            return jobs.enumerated().map { refuses($0.offset) ? nil : SDOFBatch.reference($0.element) }
        }
    }

    /// The kernel's source compiled for this CPU (`BOMBCAD_SDOF_HOST_KERNEL`, the path of
    /// `sdof-host` built from Scripts/sdof_batch/host.cpp), run on the packed jobs.
    final class HostKernelEngine: SDOFBatch.Engine, @unchecked Sendable {
        let binary: String
        init(binary: String) { self.binary = binary }
        var label: String { "the kernel's source on the CPU, in float" }
        func responses(_ jobs: [SDOFBatch.Job]) -> [SDOFResponse?] {
            let packed = SDOFBatch.Packed(jobs)
            guard let raws = try? Self.run(binary, packed) else { return jobs.map { _ in nil } }
            var answers = [SDOFResponse?](repeating: nil, count: jobs.count)
            for (k, n) in packed.taken.enumerated() { answers[n] = SDOFBatch.response(jobs[n], raws[k]) }
            return answers
        }

        static func run(_ binary: String, _ packed: SDOFBatch.Packed) throws -> [SDOFBatch.Raw] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
                "sdof-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            func write<T>(_ values: [T], _ name: String) throws -> String {
                let url = folder.appendingPathComponent(name)
                try values.withUnsafeBytes { Data($0) }.write(to: url)
                return url.path
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: binary)
            let out = folder.appendingPathComponent("results").path
            process.arguments = [
                try write(packed.jobs, "jobs"), try write(packed.bins, "bins"),
                try write(packed.tables, "tables"), out,
            ]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
            let data = try Data(contentsOf: URL(fileURLWithPath: out))
            return data.withUnsafeBytes { Array($0.bindMemory(to: SDOFBatch.Raw.self)) }
        }
    }

    /// A row of eight blocks 20 to 160 m from 500 kg, each built otherwise: every wall and roof
    /// construction, glazing plain, laminated and filmed, so that every branch of the integrator
    /// (yielding, brittle with fatigue, cracked onto a membrane, lost past the backbone) is taken.
    static func mixedRow() throws -> Scenario {
        var scene = Scenario(
            name: "Mixed row", domainSize: SIMD3(400, 60, 30), boxes: [],
            charge: Charge(mass: 500, position: SIMD3(10, 30, 0.5)))
        let kinds: [EnvelopeConstruction.Kind] = [
            .reinforcedConcrete, .unreinforcedMasonry, .reinforcedBlockwork, .profiledSteelSheeting,
            .crossLaminatedTimber, .unreinforcedMasonry, .reinforcedConcrete, .unreinforcedMasonry,
        ]
        for (n, x) in [Float(20), 32, 46, 62, 80, 100, 128, 160].enumerated() {
            let id = try scene.addEnvelopeObject(
                BuildingEnvelope(solids: [Box(min: SIMD3(x, 25, 0), max: SIMD3(x + 9, 35, 9))]))
            var construction = EnvelopeConstruction(objectID: id, source: .user, detail: "mixed \(n)")
            construction.walls = kinds[n]
            construction.wallThicknessM = EnvelopeConstruction.defaultThickness(kinds[n])
            construction.roof = n % 3 == 0 ? .profiledSteelSheeting : .reinforcedConcrete
            construction.roofThicknessM = EnvelopeConstruction.defaultThickness(construction.roof)
            construction.glazing = [GlazingMix.apartments, .commercial, .olderLowRise][n % 3]
            if n == 2 || n == 6 { construction.laminate = .facade }
            if n == 4 { construction.film = .mils(7, anchorage: .daylight) }
            scene.setEnvelopeConstruction(construction)
        }
        return scene
    }

    static func encoded(_ damage: [EnvelopeBuildingDamage]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(damage)
    }

    @Test("With no engine, nothing is batched: the judgement is the CPU's alone")
    func offByDefault() throws {
        #expect(SDOFBatch.engine == nil || SDOFBatch.isRequested)
        let ran = SDOFBatch.judged(by: nil) { 7 }
        #expect(ran == 7)
    }

    @Test("Answered by a batch, a judgement and the walls' chances are the CPU's own, to the bit")
    func sameAnswersSameJudgement() throws {
        let scene = try Self.mixedRow()
        let constructions = { (id: UUID) in scene.envelopeConstruction(for: id) }
        let estimate = FacadeLoadSurrogate.estimate(scene: scene, cellSize: 2)
        let uncertainty = FacadeLoadSurrogate.Uncertainty(yieldLogSD: 0.2, samples: 8)
        func judge() throws -> (Data, [FacadeLoadSurrogate.StructureChance]) {
            let damage = FacadeLoadSurrogate.damage(estimate, constructions: constructions).0
            let (structure, _) = FacadeLoadSurrogate.structureProbabilities(
                estimate, mass: Double(scene.charge.mass), cellSize: 2, constructions: constructions,
                uncertainty: uncertainty)
            return (try Self.encoded(damage), structure)
        }
        let plain = try judge()
        let all = ReferenceEngine()
        let batched = try SDOFBatch.$engineHere.withValue(all) { try judge() }
        #expect(all.asked > 0)
        #expect(batched.0 == plain.0)
        #expect(batched.1 == plain.1)
        // The caller's memo keeps what the batch answered, and never a stand-in.
        let kept = SDOFBatch.$engineHere.withValue(ReferenceEngine()) {
            FacadeLoadSurrogate.damage(estimate, constructions: constructions).memo
        }
        let jobs = SDOFBatch.jobs { _ = FacadeLoadSurrogate.damage(estimate, constructions: constructions) }
        #expect(!jobs.isEmpty)
        for job in jobs {
            let key = SDOFResponseMemo.Key(
                system: job.system, pressures: job.pressures, step: job.step, tail: job.tail, watch: job.watch
            )
            #expect(kept.known(key) == SDOFBatch.reference(job))
        }
        // An engine that answers only some: the CPU integrates the rest, and the answer is the same.
        let some = ReferenceEngine(refuses: { $0 % 3 == 1 })
        let partly = try SDOFBatch.$engineHere.withValue(some) { try judge() }
        #expect(some.asked > 0)
        #expect(partly.0 == plain.0)
        #expect(partly.1 == plain.1)
    }

    @Test("A response assembled from a kernel's raw answer carries the CPU's times and stress")
    func rawAnswer() throws {
        let system = SDOFSystem.elasticPlastic(massPerArea: 400, stiffness: 2e6, ultimate: 20_000, span: 3)
        let job = SDOFBatch.Job(system: system, pressures: [50_000, 50_000, 10_000], step: 1e-3, watch: 0.05)
        let h = job.stepping.h
        var raw = SDOFBatch.Raw()
        raw.peakDeflection = 0.12
        raw.peakStep = 99
        raw.passedStep = 9
        raw.velocityPassing = 3
        let response = SDOFBatch.response(job, raw)
        #expect(response.peakTime == 100 * h)
        #expect(response.passedAt == 10 * h && response.velocityPassing == 3)
        #expect(response.reboundTime == nil && response.lostResistanceAt == nil)
        #expect(response.peakStress == nil && response.equivalentStress == nil)
        #expect(response.period == system.period)
    }

    /// Where `BOMBCAD_SDOF_HOST_KERNEL` names the kernel's source built for this CPU: every
    /// response the mixed row's judgement and chances ask for, in float against double, and the
    /// judgement made on them. Without it, skipped.
    @Test(
        "The kernel's source, in float, follows the CPU's double",
        .enabled(if: ProcessInfo.processInfo.environment["BOMBCAD_SDOF_HOST_KERNEL"] != nil))
    func kernelInFloat() throws {
        let binary = ProcessInfo.processInfo.environment["BOMBCAD_SDOF_HOST_KERNEL"]!
        let scene = try Self.mixedRow()
        let constructions = { (id: UUID) in scene.envelopeConstruction(for: id) }
        var report: [String] = []
        for mass: Float in [100, 500, 2_000] {
            var scene = scene
            scene.charge.mass = mass
            let estimate = FacadeLoadSurrogate.estimate(scene: scene, cellSize: 2)
            let uncertainty = FacadeLoadSurrogate.Uncertainty(yieldLogSD: 0.2, samples: 8)
            // Every response the judgement and the chances ask for, each against its reference.
            let jobs = SDOFBatch.jobs {
                _ = EnvelopeDamageAssessment.assess(loads: estimate.loads, constructions: constructions)
            }
            let packed = SDOFBatch.Packed(jobs)
            #expect(packed.taken.count == jobs.count)
            let raws = try HostKernelEngine.run(binary, packed)
            var worstPeak = 0.0
            var worstRebound = 0.0
            var lossesDiffer = 0
            var stressWorst = 0.0
            // The branches taken, by the reference: lost, cracked onto a membrane, yielded, brittle.
            var lost = 0
            var cracked = 0
            var yielded = 0
            var brittle = 0
            for (k, n) in packed.taken.enumerated() {
                let reference = SDOFBatch.reference(jobs[n])
                if reference.lostResistanceAt != nil { lost += 1 }
                if reference.crackedAt != nil { cracked += 1 }
                if jobs[n].system.brittle != nil {
                    brittle += 1
                } else if reference.peakDeflection > reference.yieldDeflection {
                    yielded += 1
                }
                let kernel = SDOFBatch.response(jobs[n], raws[k])
                let scale = max(abs(reference.peakDeflection), abs(reference.reboundDeflection), 1e-6)
                worstPeak = max(worstPeak, abs(kernel.peakDeflection - reference.peakDeflection) / scale)
                worstRebound = max(
                    worstRebound, abs(kernel.reboundDeflection - reference.reboundDeflection) / scale)
                if (kernel.lostResistanceAt == nil) != (reference.lostResistanceAt == nil) {
                    lossesDiffer += 1
                }
                if let a = kernel.equivalentStress, let b = reference.equivalentStress, b > 0 {
                    stressWorst = max(stressWorst, abs(a - b) / b)
                }
            }
            // The judgement made on the kernel's responses against the CPU's.
            let plain = EnvelopeDamageAssessment.assess(loads: estimate.loads, constructions: constructions)
            let kernel = SDOFBatch.$engineHere.withValue(HostKernelEngine(binary: binary)) {
                EnvelopeDamageAssessment.assess(loads: estimate.loads, constructions: constructions)
            }
            let a = plain.flatMap(\.components)
            let b = kernel.flatMap(\.components)
            #expect(a.map(\.id) == b.map(\.id))
            let levelsDiffer = zip(a, b).filter { $0.levels != $1.levels }.count
            let failedDiffer = zip(a, b).filter { ($0.failedAtS == nil) != ($1.failedAtS == nil) }.count
            let worstFailedAt =
                zip(a, b).compactMap { x, y -> Double? in
                    guard let p = x.failedAtS, let q = y.failedAtS else { return nil }
                    return abs(p - q)
                }.max() ?? 0
            let chances = FacadeLoadSurrogate.structureProbabilities(
                estimate, mass: Double(mass), cellSize: 2, constructions: constructions,
                uncertainty: uncertainty
            ).0
            let kernelChances = SDOFBatch.$engineHere.withValue(HostKernelEngine(binary: binary)) {
                FacadeLoadSurrogate.structureProbabilities(
                    estimate, mass: Double(mass), cellSize: 2, constructions: constructions,
                    uncertainty: uncertainty
                ).0
            }
            let chanceWorst =
                zip(chances, kernelChances).map {
                    max(
                        abs($0.wallsModerate - $1.wallsModerate), abs($0.wallsHeavy - $1.wallsHeavy),
                        abs($0.roofModerate - $1.roofModerate))
                }.max() ?? 0
            let line = String(
                format:
                    "%5.0f kg: %d responses (%d brittle, %d yielded, %d cracked, %d lost); worst peak %.2e and rebound %.2e of the larger; losses differ %d; equivalent stress %.2e; components %d, levels differ %d, failed or not differ %d, failure times within %.2e s; walls' chances within %.3f",
                mass, jobs.count, brittle, yielded, cracked, lost, worstPeak, worstRebound, lossesDiffer,
                stressWorst, a.count, levelsDiffer,
                failedDiffer, worstFailedAt, chanceWorst)
            report.append(line)
            print("SDOF kernel in float: " + line)
            // Float against double: the deflections to a few parts in ten thousand, and at most one
            // component in fifty judged otherwise (a threshold met in one and not the other).
            #expect(worstPeak < 5e-3)
            #expect(stressWorst < 1e-3)
            #expect(levelsDiffer * 50 <= max(a.count, 50))
        }
        if let out = ProcessInfo.processInfo.environment["BOMBCAD_SDOF_HOST_REPORT"] {
            try report.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        }
    }
}
