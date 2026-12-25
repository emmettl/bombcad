import BlastCore
import DocumentKit
import Foundation
import Network
import Testing

@testable import BombCAD

/// The blast run on a Mac nearby and watched in the app (emmettl/bombcad-work#73), through a
/// sharing Mac in this process found at its port (Bonjour's answers never come to a test process),
/// with no deadlines anywhere: a step that never comes is the suite's hang limit's to catch.
@MainActor @Suite("Runs on a Mac nearby, watched here", .serialized, .longHangLimit)
struct RemoteRunTests {
    /// A small charge in a 4 m box with a gauge: a run of a few frames.
    private func document() -> ProjectDocument {
        var scene = Scenario(
            name: "Remote", domainSize: SIMD3(repeating: 4),
            boxes: [Box(min: SIMD3(2.6, 1, 0), max: SIMD3(3, 3, 1.5))],
            charge: Charge(mass: 0.01, position: SIMD3(1.5, 2, 1)))
        scene.gauges = [Gauge("Near", at: SIMD3(2.4, 2, 1))]
        var document = ProjectDocument(scenario: scene)
        document.runSettings?.resolution = "coarse"
        document.runSettings?.duration = 0.006
        return document
    }

    /// A sharing Mac in this process, its sessions' workers in-process too, and a Mac paired with
    /// it (the key given to both, as pairing would leave them).
    @MainActor private struct Pair {
        let server: NearbyServer
        let serverStore: MemoryPairingStore
        let clientStore: MemoryPairingStore
        var host: String { NearbyWorkers.host(serverStore.me.name) }

        init() throws {
            serverStore = MemoryPairingStore(name: "Studio \(UUID().uuidString.prefix(8))")
            clientStore = MemoryPairingStore(name: "Laptop")
            let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
            try clientStore.keep(.init(peer: serverStore.me, key: key))
            try serverStore.keep(.init(peer: clientStore.me, key: key))
            server = NearbyServer(store: serverStore) { _, _ in
                false
            } startWorker: { input, output, _ in
                Task { @MainActor in
                    await SweepWorker.serve(input: input, output: output)
                    try? output.close()
                }
            }
            server.limits = .none
            try server.start()
        }

        /// A session, or one resuming the held run `resume`.
        func connect(resume: UUID? = nil) async throws -> SweepWorkerClient {
            let server = server
            let store = serverStore
            return try await NearbyWorkers.connect(
                host: host, resume: resume, store: clientStore, discovery: .seconds(600),
                resolve: { id, service, _ in
                    guard id == store.me.id else { throw NearbyError.notFound("That Mac") }
                    let port = try await server.port(of: service)
                    return NearbyBrowser.Found(
                        name: store.me.name, advert: .mine(id),
                        endpoint: .hostPort(host: "127.0.0.1", port: port),
                        interfaces: [])
                }, limits: .none)
        }
    }

    private func job(_ document: ProjectDocument, name: String) throws -> WatchJob {
        WatchJob(
            id: UUID(), name: name, project: SweepWorkerArchive(try document.makeArchive()), frameInterval: 1,
            view: ViewSpec(sceneStride: 2, ackWait: 600), keepsRunning: true)
    }

    @Test("A run kept going when its connection drops is watched again, and its result fetched")
    func heldAcrossADrop() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        let document = document()
        let inputs = try HeadlessRun.inputs(
            for: document, options: HeadlessRun.Options(project: URL(filePath: "/dev/null")))
        let job = try job(document, name: "Held")

        // The first frame arrives, and the link drops before it is acknowledged.
        let first = try await pair.connect()
        var setups = 0
        var frames = 0
        do {
            _ = try await first.watch(
                job, setup: { _ in setups += 1 },
                frame: { _, _ in
                    frames += 1
                    first.drop()
                })
            Issue.record("The watch went on after its connection dropped.")
        } catch {
            #expect(first.isClosed)
        }
        #expect(setups == 1 && frames == 1)

        // Another session takes it up: the view's setup again, then the rest, and the result.
        let second = try await pair.connect(resume: job.id)
        var again = 0
        let result = try await second.resumeWatch(
            job.id, setup: { _ in again += 1 },
            frame: { header, _ in second.writer.enqueue(.viewAck(job.id, header.frame)) })
        #expect(again == 1)
        let run = try second.checkedRun(result.archive, name: "Held", inputs: inputs)
        #expect(run.stepCount > 0 && !run.gauges.isEmpty)
        second.close()

        // Collected, it is let go: no session can take it up again.
        while pair.server.sessionCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        await #expect(throws: NearbyError.self) { _ = try await pair.connect(resume: job.id) }
        // Nor one never held.
        await #expect(throws: NearbyError.self) { _ = try await pair.connect(resume: UUID()) }
    }

    /// What the sharing Mac's log has said, for a test to wait on.
    @MainActor private final class Heard { var lines: [String] = [] }

    @Test("A held run that ended before it is taken up hands over its view's setup and its result")
    func endedBeforeTheResume() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        let heard = Heard()
        pair.server.log = { heard.lines.append($0) }
        let document = document()
        let inputs = try HeadlessRun.inputs(
            for: document, options: HeadlessRun.Options(project: URL(filePath: "/dev/null")))
        let job = try job(document, name: "Ended")
        let first = try await pair.connect()
        _ = try? await first.watch(job) { _, _ in first.drop() }
        while !heard.lines.contains(where: { $0.hasPrefix("A held run ended") }) {
            try await Task.sleep(for: .milliseconds(10))
        }

        // The sharing Mac hands over the setup and the end as the session opens; they have all
        // arrived before the resume is asked for, as they may on a loaded Mac, and are kept for it.
        let second = try await pair.connect(resume: job.id)
        func endHeld() -> Bool {
            second.heldForResume.contains { if case .finished = $0.message { true } else { false } }
        }
        while !endHeld() { try await Task.sleep(for: .milliseconds(10)) }
        var setups = 0
        let result = try await second.resumeWatch(
            job.id, setup: { _ in setups += 1 },
            frame: { _, _ in Issue.record("A frame of a run that had ended.") })
        #expect(setups == 1 && second.heldForResume.isEmpty)
        let run = try second.checkedRun(result.archive, name: "Ended", inputs: inputs)
        #expect(run.stepCount > 0 && !run.gauges.isEmpty)
        second.close()
    }

    @Test("A run not asked to keep going stops with its connection, as before")
    func notHeld() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        var job = try job(document(), name: "Not held")
        job.keepsRunning = false
        let first = try await pair.connect()
        _ = try? await first.watch(job) { _, _ in first.drop() }
        while pair.server.sessionCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        await #expect(throws: NearbyError.self) { _ = try await pair.connect(resume: job.id) }
    }

    /// A model sending its runs to the pair's sharing Mac.
    private func model(_ pair: Pair) async throws -> SimulationModel {
        let model = SimulationModel(document: document(), playbackSpeed: .unlimited)
        model.remoteConnect = { _, resume in try await pair.connect(resume: resume) }
        model.remoteSilenceLimit = nil
        model.runHost = pair.host
        while !model.experimentIsReady { try await Task.sleep(for: .milliseconds(5)) }
        return model
    }

    private func waitWhileActive(_ remote: RemoteRun) async throws {
        while remote.isActive { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("Run on a Mac nearby draws its frames here and comes back kept, to replay and compare")
    func appRun() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        let model = try await model(pair)
        model.toggleRun()
        let remote = try #require(model.remoteRun)
        #expect(!model.isRunning)
        try await waitWhileActive(remote)
        #expect(remote.phase == .finished && remote.framesShown > 0 && remote.bytesReceived > 0)
        let run = try #require(model.savedRuns.last)
        #expect(run.name == remote.name && run.stepCount > 0)
        // Its recording replays as a run here does, its last frame shown.
        #expect(model.replayableRuns.map(\.id) == [run.id])
        let playback = try #require(model.playback)
        #expect(playback.index == playback.count - 1 && playback.count >= 2)
        playback.seek(to: 0)
        #expect(playback.index == 0)
        // Its histories are on the charts.
        #expect(model.traces.first?.points.isEmpty == false)
        // The same job watched through a worker here, with no relay, comes to the same run: the
        // other Mac ran exactly these inputs, and relaying them changed nothing.
        let (local, localServer) = localWorker()
        _ = try await local.start()
        var job = remote.job
        job.id = UUID()
        job.keepsRunning = false
        let here = try await local.watch(job) { header, _ in
            local.writer.enqueue(.viewAck(job.id, header.frame))
        }
        let same = try local.checkedRun(here.archive, name: remote.name, inputs: remote.inputs)
        #expect(same.gauges == run.gauges && same.stepCount == run.stepCount)
        local.close()
        await localServer.value
    }

    @Test("A dropped link says so, and the run is watched again or its result fetched later")
    func appDrop() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        let model = try await model(pair)
        // The link drops at the first frame.
        var dropped = false
        model.onRemoteFrame = { remote in
            guard !dropped else { return }
            dropped = true
            remote.client?.drop()
        }
        model.toggleRun()
        let remote = try #require(model.remoteRun)
        try await waitWhileActive(remote)
        #expect(dropped)
        do {
            guard case .lost(let reason) = remote.phase else {
                Issue.record("Not lost but \(remote.phase)")
                return
            }
            #expect(reason.contains("carries on"))
            // Later, then fetched.
            model.fetchRemoteResultLater()
            #expect(remote.phase == .waiting && remote.canResume)
            model.resumeRemoteRun()
        }
        while remote.phase != .finished {
            if case .failed(let reason) = remote.phase {
                Issue.record("Failed: \(reason)")
                return
            }
            if case .lost(let reason) = remote.phase {
                Issue.record("Lost again: \(reason)")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.savedRuns.last?.name == remote.name)
    }

    /// The test scene run for longer, so that a pause reaches the worker well before the end.
    private func longer() -> ProjectDocument {
        var document = document()
        document.runSettings?.duration = 0.03
        return document
    }

    @Test(
        "Paused there, the run holds while it reports; let go, it comes to the same run as one never paused")
    func pauseHolds() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        let document = longer()
        let job = try job(document, name: "Paused")
        let client = try await pair.connect()
        var paused = false
        var reportsWhilePaused = 0
        var framesWhilePaused = 0
        var finishedWhilePaused = true
        let result = try await client.watch(
            job,
            setup: { _ in
                // Before its first frame.
                paused = true
                client.pause(job.id, true)
            },
            progress: { _ in
                guard paused else { return }
                reportsWhilePaused += 1
                if reportsWhilePaused == 3 {
                    // Still going, held: it reports, and has not ended.
                    finishedWhilePaused = false
                    paused = false
                    client.pause(job.id, false)
                }
            },
            frame: { header, _ in
                if paused { framesWhilePaused += 1 }
                client.writer.enqueue(.viewAck(job.id, header.frame))
            })
        #expect(!finishedWhilePaused)
        // Those on their way when the pause arrived, at most the window's.
        #expect(framesWhilePaused <= 2)
        let inputs = try HeadlessRun.inputs(
            for: document, options: HeadlessRun.Options(project: URL(filePath: "/dev/null")))
        let run = try client.checkedRun(result.archive, name: "Paused", inputs: inputs)

        // The same job never paused: holding between batches changed nothing.
        var again = try self.job(document, name: "Paused")
        again.keepsRunning = false
        let unpaused = try await client.watch(again) { header, _ in
            client.writer.enqueue(.viewAck(again.id, header.frame))
        }
        let same = try client.checkedRun(unpaused.archive, name: "Paused", inputs: inputs)
        #expect(same.gauges == run.gauges && same.stepCount == run.stepCount)
        client.close()
    }

    @Test("A paused run whose link drops goes on there, and its result is fetched later")
    func pausedDrop() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        let document = longer()
        let job = try job(document, name: "Dropped while paused")
        let first = try await pair.connect()
        var paused = false
        do {
            _ = try await first.watch(
                job,
                setup: { _ in
                    paused = true
                    first.pause(job.id, true)
                },
                progress: { _ in if paused { first.drop() } },
                frame: { header, _ in first.writer.enqueue(.viewAck(job.id, header.frame)) })
            Issue.record("The watch went on after its connection dropped.")
        } catch {
            #expect(first.isClosed)
        }
        // Nobody to let it go: the sharing Mac does, so that it ends rather than holding the GPU.
        let second = try await pair.connect(resume: job.id)
        let result = try await second.resumeWatch(job.id) { header, _ in
            second.writer.enqueue(.viewAck(job.id, header.frame))
        }
        let inputs = try HeadlessRun.inputs(
            for: document, options: HeadlessRun.Options(project: URL(filePath: "/dev/null")))
        #expect(try second.checkedRun(result.archive, name: job.name, inputs: inputs).stepCount > 0)
        second.close()
    }

    @Test(
        "Paused, edited and run again: the new run goes over the same connection, sending only what changed")
    func rerunWithEdits() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        let model = SimulationModel(document: longer(), playbackSpeed: .unlimited)
        model.remoteConnect = { _, resume in try await pair.connect(resume: resume) }
        model.remoteSilenceLimit = nil
        model.runHost = pair.host
        while !model.experimentIsReady { try await Task.sleep(for: .milliseconds(5)) }
        model.onRemoteFrame = { remote in
            if !remote.paused, !remote.handingOver, remote.framesShown == 1 { model.toggleRun() }
        }
        model.toggleRun()
        let first = try #require(model.remoteRun)
        while !first.paused {
            try #require(first.isActive)
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!model.remoteRunEdited)
        // Edited here while it is held there.
        model.onRemoteFrame = nil
        model.settings.scenario.charge.mass = 0.02
        model.settingsChanged()
        #expect(model.remoteRunEdited)
        while !model.experimentIsReady || model.rebuildPending { try await Task.sleep(for: .milliseconds(5)) }
        model.rerunRemoteWithEdits()
        while model.remoteRun === first { try await Task.sleep(for: .milliseconds(5)) }
        let second = try #require(model.remoteRun)
        #expect(first.phase == .stopped)
        try await waitWhileActive(second)
        #expect(second.phase == .finished)
        let run = try #require(model.savedRuns.last)
        #expect(run.name == second.name && run.scenario.charge.mass == 0.02)
        // The scene went again; the files unchanged were named, not sent.
        #expect(second.projectBytes.sent > 0 && second.projectBytes.reused > 0)
        // One connection all along, still open for the next.
        #expect(pair.server.sessionCount == 1 && model.remoteSession?.client.isClosed == false)
        model.closeRemoteSession()
        while pair.server.sessionCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("A run sent from the app brings back the project's thermal radiation and ground points")
    func companions() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        var document = document()
        var thermal = ThermalSpec()
        thermal.luminousTemperature = 1000
        thermal.samples = 16
        document.thermal = thermal
        var ground = GroundShockSpec()
        ground.line = .init(from: SIMD2(0.5, 2), to: SIMD2(2, 2), count: 3)
        ground.depths = [0, 1]
        document.groundShock = ground
        let model = SimulationModel(document: document, playbackSpeed: .unlimited)
        model.remoteConnect = { _, resume in try await pair.connect(resume: resume) }
        model.remoteSilenceLimit = nil
        model.runHost = pair.host
        while !model.experimentIsReady { try await Task.sleep(for: .milliseconds(5)) }
        model.toggleRun()
        let remote = try #require(model.remoteRun)
        try await waitWhileActive(remote)
        if case .failed(let reason) = remote.phase { Issue.record("Failed: \(reason)") }
        let run = try #require(model.savedRuns.last)
        #expect(run.thermal != nil && run.groundShock != nil)
        #expect(run.groundShock?.result.points.isEmpty == false)
        // Its recording replays the thermal paint as it was sent, on receivers laid out here.
        let playback = try #require(model.playback)
        #expect(!model.thermalReceivers.isEmpty)
        #expect(playback.layers.thermal.value?.fluence.count == model.thermalReceivers.count)
        #expect(model.replayedThermalPaint(.fluence) != nil)
    }

    @Test("A run watched not as the app leaves the project's own thermal radiation and cloud, and is kept")
    func notAsApp() async throws {
        var document = document()
        var thermal = ThermalSpec()
        thermal.luminousTemperature = 1000
        thermal.samples = 16
        document.thermal = thermal
        document.cloud = CloudSpec()
        // `BombCAD watch` without `--as-app`, through a worker in this process.
        let (local, localServer) = localWorker()
        _ = try await local.start()
        var job = try job(document, name: "Not as the app")
        job.keepsRunning = false
        let result = try await local.watch(job) { header, _ in
            local.writer.enqueue(.viewAck(job.id, header.frame))
        }
        let returned = try ProjectDocument(archive: result.archive.archive())
        let run = try #require(returned.savedRuns.first { $0.name == job.name })
        // Kept at once, with neither: they are `--thermal`'s and `--cloud`'s to ask for.
        #expect(run.thermal == nil && run.cloud == nil && run.stepCount > 0)
        local.close()
        await localServer.value
    }

    /// Every frame of `playback`: its time, layers and fragments.
    private func frames(_ playback: TimelinePlayback) throws -> [(
        time: Double, layers: TimelineLayers, fragments: FragmentLive?
    )] {
        try (0..<playback.count).map { n in
            try playback.show(n)
            return (playback.time, playback.layers, playback.frame?.fragments)
        }
    }

    @Test(
        "A remote run's fragments, ground points and envelopes are drawn here as it goes, and replay as a run here records them"
    )
    func overlay() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        var document = try EnvelopeVentingAppTests().document(vented: true)
        var spec = FragmentSpec()
        spec.casingMass = 0.05
        spec.count = 300
        spec.tracers = 40
        spec.tracerRegion = Box(min: SIMD3(5, 1, 0.5), max: SIMD3(9, 4, 2))
        document.fragments = spec
        var ground = GroundShockSpec()
        ground.line = .init(from: SIMD2(2, 2), to: SIMD2(12, 2), count: 4)
        document.groundShock = ground

        // There: what each frame sends is drawn here.
        let model = SimulationModel(document: document, playbackSpeed: .unlimited)
        model.remoteConnect = { _, resume in try await pair.connect(resume: resume) }
        model.remoteSilenceLimit = nil
        model.runHost = pair.host
        while !model.experimentIsReady { try await Task.sleep(for: .milliseconds(5)) }
        var drawn = (fragments: 0, ground: 0, codes: 0)
        model.onRemoteFrame = { [weak model] remote in
            guard let model, model.shownRemoteRun === remote else { return }
            let dots = model.remoteDots(remote, model.renderSettings)
            if dots.contains(where: { $0.w < 1 }) { drawn.fragments += 1 }
            if remote.overlay.groundDots.value?.contains(where: { $0.w > 3 }) == true { drawn.ground += 1 }
            if remote.overlay.layers.envelopeCodes.value != nil { drawn.codes += 1 }
        }
        model.toggleRun()
        let remote = try #require(model.remoteRun)
        try await waitWhileActive(remote)
        if case .failed(let reason) = remote.phase { Issue.record("Failed: \(reason)") }
        #expect(remote.phase == .finished && remote.overlayBytes > 0)
        #expect(drawn.fragments > 0 && drawn.ground > 0 && drawn.codes > 0, "\(drawn)")
        // Its ground points as the run left them, as a run here leaves them.
        let kept = try #require(model.savedRuns.last?.groundShock)
        #expect(model.groundShockDots().count == kept.result.dots.count && !kept.result.dots.isEmpty)
        let there = try frames(try #require(model.playback))

        // Here, recorded as a run here records.
        let local = SimulationModel(document: document, playbackSpeed: .unlimited)
        local.recordsTimelines = true
        local.catchUpLimits = .unbounded
        while !local.experimentIsReady { try await Task.sleep(for: .milliseconds(5)) }
        local.run()
        while local.isRunning || local.hasPendingGPUWork || local.recentTimeline == nil {
            try #require(local.errorMessage == nil)
            try await Task.sleep(for: .milliseconds(5))
        }
        let broke = try #require(local.solver?.envelopeVentingSnapshot()?.panes.first?.brokenAtS)
        local.replay(nil)
        defer {
            local.stopReplay()
            if let recent = local.recentTimeline { try? FileManager.default.removeItem(at: recent) }
        }
        let here = try frames(try #require(local.playback))

        // The pane breaks in both at the same time, and its building is coloured from then.
        let particles = try #require(here.last?.fragments?.positions.count)
        #expect(particles > 300)
        for (name, frames) in [("there", there), ("here", here)] {
            for frame in frames {
                let panes = try #require(frame.layers.vents.value?.panes, "\(name) \(frame.time) s")
                if frame.time < broke - 1e-6 { #expect(panes == [false], "\(name) \(frame.time) s") }
                if frame.time > broke + 1e-6 {
                    #expect(
                        panes == [true] && (frame.layers.envelopeCodes.value?.first ?? 0) >= 2,
                        "\(name) \(frame.time) s")
                }
            }
            // The fragments are in every frame after the first, all of them.
            for frame in frames.dropFirst() {
                #expect(
                    frame.fragments?.positions.count == particles && frame.fragments?.fragmentCount == 300,
                    "\(name) \(frame.time) s")
            }
        }
        // And the last frames hold the same: the damage judged at the end, the panes, the fragments.
        let (a, b) = (try #require(there.last), try #require(here.last))
        #expect(abs(a.time - b.time) < 1e-9)
        #expect(a.layers.envelopeCodes == b.layers.envelopeCodes && a.layers.vents == b.layers.vents)
        #expect(a.fragments?.positions.count == b.fragments?.positions.count)
    }

    @Test("Stopped, the run ends there and nothing is kept")
    func appStop() async throws {
        let pair = try Pair()
        defer { pair.server.stop() }
        let model = try await model(pair)
        model.toggleRun()
        let remote = try #require(model.remoteRun)
        while remote.phase == .connecting { try await Task.sleep(for: .milliseconds(2)) }
        model.stopRemoteRun()
        try await waitWhileActive(remote)
        // It may have finished before the stop reached it.
        #expect(remote.phase == .stopped || remote.phase == .finished)
        if remote.phase == .stopped { #expect(model.savedRuns.isEmpty) }
        while pair.server.sessionCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
    }
}
