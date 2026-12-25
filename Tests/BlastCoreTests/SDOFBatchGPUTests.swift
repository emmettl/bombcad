import Foundation
import Metal
import Testing
import simd

@testable import BlastCore
@testable import BlastModel

/// SDOF responses in a batch on the GPU (`SDOFBatchGPU`, SDOFBatch.metal; opt-in through
/// `BOMBCAD_SDOF_GPU`) against the CPU's double (`SDOFBatch.reference`): each response, and the
/// judgement and the walls' chances made on them. Its kernel's source is checked in float on Linux
/// too (`SDOFBatchTests.kernelInFloat`, Scripts/sdof_batch/host.cpp); this is the GPU's own
/// arithmetic.
@Suite("SDOF batch on the GPU", .serialized)
struct SDOFBatchGPUTests {
    static var available: Bool { MTLCreateSystemDefaultDevice() != nil }

    /// A row of eight blocks of every construction, as `SDOFBatchTests.mixedRow`.
    static func mixedRow(mass: Float) throws -> Scenario {
        var scene = Scenario(
            name: "Mixed row", domainSize: SIMD3(400, 60, 30), boxes: [],
            charge: Charge(mass: mass, position: SIMD3(10, 30, 0.5)))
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

    @Test(
        "Each response as the CPU's to float, and the judgement and chances on them", .enabled(if: available))
    func againstCPU() throws {
        let gpu = try SDOFBatchGPU()
        for mass: Float in [100, 500, 2_000] {
            let scene = try Self.mixedRow(mass: mass)
            let constructions = { (id: UUID) in scene.envelopeConstruction(for: id) }
            let estimate = FacadeLoadSurrogate.estimate(scene: scene, cellSize: 2)
            let jobs = SDOFBatch.jobs {
                _ = EnvelopeDamageAssessment.assess(loads: estimate.loads, constructions: constructions)
            }
            let answers = gpu.responses(jobs)
            #expect(answers.allSatisfy { $0 != nil })
            var worstPeak = 0.0
            var worstStress = 0.0
            var lossesDiffer = 0
            for (job, answer) in zip(jobs, answers) {
                guard let answer else { continue }
                let reference = SDOFBatch.reference(job)
                let scale = max(abs(reference.peakDeflection), abs(reference.reboundDeflection), 1e-6)
                worstPeak = max(worstPeak, abs(answer.peakDeflection - reference.peakDeflection) / scale)
                if (answer.lostResistanceAt == nil) != (reference.lostResistanceAt == nil) {
                    lossesDiffer += 1
                }
                if let a = answer.equivalentStress, let b = reference.equivalentStress, b > 0 {
                    worstStress = max(worstStress, abs(a - b) / b)
                }
            }
            let plain = EnvelopeDamageAssessment.assess(loads: estimate.loads, constructions: constructions)
            let batched = SDOFBatch.$engineHere.withValue(gpu) {
                EnvelopeDamageAssessment.assess(loads: estimate.loads, constructions: constructions)
            }
            let a = plain.flatMap(\.components)
            let b = batched.flatMap(\.components)
            #expect(a.map(\.id) == b.map(\.id))
            let levelsDiffer = zip(a, b).filter { $0.levels != $1.levels }.count
            let uncertainty = FacadeLoadSurrogate.Uncertainty(yieldLogSD: 0.2, samples: 8)
            func chances() -> [FacadeLoadSurrogate.StructureChance] {
                FacadeLoadSurrogate.structureProbabilities(
                    estimate, mass: Double(mass), cellSize: 2, constructions: constructions,
                    uncertainty: uncertainty
                ).chances
            }
            let cpuChances = chances()
            let gpuChances = SDOFBatch.$engineHere.withValue(gpu) { chances() }
            let chanceWorst =
                zip(cpuChances, gpuChances).map {
                    max(
                        abs($0.wallsModerate - $1.wallsModerate), abs($0.wallsHeavy - $1.wallsHeavy),
                        abs($0.roofModerate - $1.roofModerate))
                }.max() ?? 0
            print(
                String(
                    format:
                        "SDOF on the GPU, %5.0f kg: %d responses; worst peak %.2e of the larger; losses differ %d; equivalent stress %.2e; components %d, levels differ %d; chances within %.3f",
                    mass, jobs.count, worstPeak, lossesDiffer, worstStress, a.count, levelsDiffer, chanceWorst
                ))
            #expect(worstPeak < 5e-3)
            #expect(worstStress < 1e-3)
            #expect(levelsDiffer * 50 <= max(a.count, 50))
        }
    }

    /// Its speed against the CPU's cores, on the mixed row's responses repeated to a district's
    /// count (`BOMBCAD_SDOF_GPU_TIMING=<count>`, for example 200000). Prints both; asserts nothing.
    @Test(
        "Its time against the CPU's cores on a district's count of responses",
        .enabled(if: available && ProcessInfo.processInfo.environment["BOMBCAD_SDOF_GPU_TIMING"] != nil))
    func timing() throws {
        let count = Int(ProcessInfo.processInfo.environment["BOMBCAD_SDOF_GPU_TIMING"]!) ?? 100_000
        let scene = try Self.mixedRow(mass: 500)
        let constructions = { (id: UUID) in scene.envelopeConstruction(for: id) }
        let estimate = FacadeLoadSurrogate.estimate(scene: scene, cellSize: 2)
        let distinct = SDOFBatch.jobs {
            _ = EnvelopeDamageAssessment.assess(loads: estimate.loads, constructions: constructions)
        }
        // Each repeat's load scaled a little, so that no two jobs are the same.
        let jobs = (0..<count).map { n -> SDOFBatch.Job in
            var job = distinct[n % distinct.count]
            let scale = 1 + 1e-4 * Double(n / distinct.count)
            job.pressures = job.pressures.map { $0 * scale }
            return job
        }
        let gpu = try SDOFBatchGPU()
        let startGPU = Date()
        let answers = gpu.responses(jobs)
        let gpuS = Date().timeIntervalSince(startGPU)
        var cpu = [SDOFResponse?](repeating: nil, count: jobs.count)
        let startCPU = Date()
        cpu.withUnsafeMutableBufferPointer { out in
            concurrently(iterations: jobs.count) { n in out[n] = SDOFBatch.reference(jobs[n]) }
        }
        let cpuS = Date().timeIntervalSince(startCPU)
        print(
            String(
                format:
                    "SDOF timing: %d responses; GPU %.2f s wall (%.2f s on the GPU), CPU's cores %.2f s; answered %d",
                jobs.count, gpuS, gpu.lastGPUSeconds, cpuS, answers.compactMap { $0 }.count))
    }
}
