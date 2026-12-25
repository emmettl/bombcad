import BlastCore
import SwiftUI

#if os(macOS)
    import AppKit
#endif

/// `BombCAD run …` runs a project without a window (see `HeadlessRun`), `BombCAD sweep …` runs a
/// sweep (see `HeadlessSweep`), `BombCAD ensemble …` reruns validation cases over their uncertain
/// inputs (see `HeadlessEnsemble`), `BombCAD cloud …` follows a run's cloud again (see `HeadlessCloud`), `BombCAD worker` serves sweep cases over its standard input and output (see `SweepWorker`), `BombCAD serve`, `pair` and `nearby` share a GPU with Macs nearby (see `HeadlessNearby`), `BombCAD watch …` runs a project on another Mac and watches it from this one (see `HeadlessWatch`), `BombCAD field-model check` runs the learned field model once on a built-in district to see whether it fits this Mac (see `HeadlessFieldModel`), `BombCAD live-bench` times the explorer's Beirut dragged by the learned response and the live wave (see `LiveBench`), `BombCAD interface-smoke` draws a new document's views offscreen through a change of source (see `InterfaceSmoke`); anything else opens the app.
@main
enum BombCADMain {
    static func main() {
        #if !os(macOS)
            // On an iPad, BombCAD is the viewer of runs kept on a Mac nearby (emmettl/bombcad-work#43).
            ViewerApp.main()
        #else
            mainOnMac()
        #endif
    }

    #if os(macOS)
        @MainActor private static func mainOnMac() {
            // A worker's connection that drops must fail a write, not end the process: the models it
            // ran carry on here (see `ResilientFrameConsumer`).
            signal(SIGPIPE, SIG_IGN)
            // `BOMBCAD_SDOF_GPU=1`: damage judgements' SDOF responses in batches on the GPU (opt-in).
            SDOFBatchGPU.installIfRequested()
            let arguments = Array(CommandLine.arguments.dropFirst())
            switch arguments.first {
            case "run":
                Task { @MainActor in
                    exit(await HeadlessRun.main(Array(arguments.dropFirst())))
                }
            case "watch":
                Task { @MainActor in
                    exit(await HeadlessWatch.main(Array(arguments.dropFirst())))
                }
            case "sweep":
                Task { @MainActor in
                    exit(await HeadlessSweep.main(Array(arguments.dropFirst())))
                }
            case "ensemble":
                Task { @MainActor in
                    exit(await HeadlessEnsemble.main(Array(arguments.dropFirst())))
                }
            case "cloud":
                exit(HeadlessCloud.main(Array(arguments.dropFirst())))
            case "field-model":
                exit(HeadlessFieldModel.main(Array(arguments.dropFirst())))
            case "live-bench":
                exit(LiveBench.main(Array(arguments.dropFirst())))
            case "interface-smoke":
                Task { @MainActor in exit(InterfaceSmoke.main()) }
            case "serve", "pair", "nearby":
                Task { @MainActor in
                    exit(await HeadlessNearby.main(arguments[0], Array(arguments.dropFirst())))
                }
            case "worker":
                Task { @MainActor in
                    exit(await SweepWorker.main(Array(arguments.dropFirst())))
                }
            default:
                AppPreferences.migrate()
                BombCADApp.main()
                return
            }
            dispatchMain()
        }
    #endif
}

#if os(macOS)
    struct BombCADApp: App {
        @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

        var body: some Scene {
            DocumentGroup(allowCreating: true) { file in
                ProjectWindow(file: file)
            } makeDocument: { configuration, _ in
                ProjectFile(configuration: configuration)
            }
            .defaultSize(width: 1440, height: 920)
            .commands {
                NewDistrictCommands()
                QuarryFaceCommands()
                SimulationCommands()
                HelpCommands()
            }

            Window("New District", id: "new-district") {
                NewDistrictView()
            }
            .defaultSize(width: 620, height: 820)
            .windowResizability(.contentMinSize)

            // Experimental and illustrative (File ▸ New Quarry Face): not a blast-design aid.
            Window("Quarry Face (Experimental)", id: "quarry-face") {
                QuarryFaceView()
            }
            .defaultSize(width: 1400, height: 860)

            Window("BombCAD Help", id: "help") {
                HelpView()
            }
            .defaultSize(width: 780, height: 620)
            .windowResizability(.contentMinSize)

            Settings {
                AppSettingsView()
            }
        }
    }

    final class AppDelegate: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ notification: Notification) {
            // When launched with `swift run` there is no app bundle, so ask for a regular
            // foreground app explicitly.
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            NearbySharing.shared.restore()
            DispatchQueue.global(qos: .background).async { RunTimelineRecorder.removeStaleStaging() }
        }
    }
#endif
