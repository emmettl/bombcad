import BlastModel
import Foundation
import Metal

/// SDOF responses in a batch on the GPU (`sdofBatch` in SDOFBatch.metal): every system and load a
/// judgement asks for, a thread each, stepped as `SDOFSystem.integrate` steps them but in float.
/// Opt-in: `installIfRequested()` installs it as `SDOFBatch.engine` only where
/// `BOMBCAD_SDOF_GPU=1` is set; otherwise every response stays on the CPU, as before. See
/// `SDOFBatch` for how a judgement's responses reach it and what it changes.
///
/// The jobs go in chunks of at most `chunkBins` pressures, longest first, a command buffer a chunk,
/// so that a district's hundreds of thousands of loads never need their bins on the GPU at once.
/// A job it cannot take (a step count past Int32, a table too short) is left to the CPU.
public final class SDOFBatchGPU: SDOFBatch.Engine, @unchecked Sendable {
    /// The most pressures a chunk's jobs carry: 32 M floats, 128 MB.
    static let chunkBins = 32 << 20

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private let lock = NSLock()
    /// The GPU's own time on the last batch, s.
    public private(set) var lastGPUSeconds = 0.0

    public var label: String { "GPU" }

    public init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device, let queue = device.makeCommandQueue() else {
            throw BlastError.missingShader("SDOFBatch.metal")
        }
        guard
            let url = Bundle.module.url(
                forResource: "SDOFBatch", withExtension: "metal", subdirectory: "Shaders")
        else { throw BlastError.missingShader("SDOFBatch.metal") }
        let options = MTLCompileOptions()
        // As the CPU's: no reassociation, and `pow` to its precise form (glass's fatigue integral).
        options.mathMode = .safe
        options.mathFloatingPointFunctions = .precise
        let library = try device.makeLibrary(
            source: try String(contentsOf: url, encoding: .utf8), options: options)
        guard let function = library.makeFunction(name: "sdofBatch") else {
            throw BlastError.missingFunction("sdofBatch")
        }
        pipeline = try device.makeComputePipelineState(function: function)
        self.device = device
        self.queue = queue
    }

    /// Installs a GPU batch as `SDOFBatch.engine` where `BOMBCAD_SDOF_GPU` asks for it and there
    /// is a GPU; says so on standard error either way. Returns whether one is installed.
    @discardableResult
    public static func installIfRequested() -> Bool {
        guard SDOFBatch.isRequested else { return false }
        if SDOFBatch.engine != nil { return true }
        do {
            SDOFBatch.engine = try SDOFBatchGPU()
            FileHandle.standardError.write(
                Data("BOMBCAD_SDOF_GPU: SDOF responses in batches on the GPU\n".utf8))
            return true
        } catch {
            FileHandle.standardError.write(
                Data("BOMBCAD_SDOF_GPU: no GPU batch (\(error)); SDOF responses stay on the CPU\n".utf8))
            return false
        }
    }

    public func responses(_ jobs: [SDOFBatch.Job]) -> [SDOFResponse?] {
        lock.lock()
        defer { lock.unlock() }
        var answers = [SDOFResponse?](repeating: nil, count: jobs.count)
        // Longest first, so that a chunk's, and a SIMD group's, threads take about as many steps.
        let steps = jobs.map { $0.stepping.total }
        let order = jobs.indices.sorted { steps[$0] > steps[$1] }
        var gpuSeconds = 0.0
        var start = 0
        while start < order.count {
            var end = start
            var carried = 0
            while end < order.count,
                end == start || carried + jobs[order[end]].pressures.count <= Self.chunkBins
            {
                carried += jobs[order[end]].pressures.count
                end += 1
            }
            let chunk = Array(order[start..<end])
            start = end
            let packed = SDOFBatch.Packed(chunk.map { jobs[$0] })
            guard !packed.jobs.isEmpty,
                let raws = run(packed.jobs, bins: packed.bins, tables: packed.tables, seconds: &gpuSeconds)
            else { continue }
            for (k, n) in packed.taken.enumerated() {
                answers[chunk[n]] = SDOFBatch.response(jobs[chunk[n]], raws[k])
            }
        }
        lastGPUSeconds = gpuSeconds
        return answers
    }

    /// The kernel on `jobs`, in their order (they come longest first); nil if the GPU failed.
    private func run(
        _ jobs: [SDOFBatch.KernelJob], bins: [Float], tables: [SIMD2<Float>], seconds: inout Double
    )
        -> [SDOFBatch.Raw]?
    {
        func buffer<T>(_ values: [T]) -> MTLBuffer? {
            values.withUnsafeBytes { raw in
                device.makeBuffer(
                    bytes: raw.baseAddress ?? UnsafeRawPointer(bitPattern: 16)!, length: max(raw.count, 16),
                    options: .storageModeShared)
            }
        }
        var count = UInt32(jobs.count)
        guard let jobBuffer = buffer(jobs), let binBuffer = buffer(bins.isEmpty ? [0] : bins),
            let tableBuffer = buffer(tables.isEmpty ? [SIMD2<Float>.zero] : tables),
            let results = device.makeBuffer(
                length: MemoryLayout<SDOFBatch.Raw>.stride * jobs.count, options: .storageModeShared),
            let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder()
        else { return nil }
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(jobBuffer, offset: 0, index: 0)
        encoder.setBuffer(binBuffer, offset: 0, index: 1)
        encoder.setBuffer(tableBuffer, offset: 0, index: 2)
        encoder.setBuffer(results, offset: 0, index: 3)
        encoder.setBytes(&count, length: MemoryLayout<UInt32>.size, index: 4)
        let width = min(pipeline.maxTotalThreadsPerThreadgroup, 64)
        encoder.dispatchThreads(
            MTLSize(width: jobs.count, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1))
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed else { return nil }
        seconds += max(commands.gpuEndTime - commands.gpuStartTime, 0)
        let pointer = results.contents().bindMemory(to: SDOFBatch.Raw.self, capacity: jobs.count)
        return Array(UnsafeBufferPointer(start: pointer, count: jobs.count))
    }
}
