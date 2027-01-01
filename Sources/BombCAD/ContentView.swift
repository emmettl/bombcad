#if os(macOS)
    import AppKit
    import BlastCore
    import BlastRender
    import SwiftUI
    import UniformTypeIdentifiers

    struct ContentView: View {
        @Bindable var model: SimulationModel
        @Environment(\.newDocument) private var newDocument
        @Environment(\.openWindow) private var openWindow
        @State private var isImportingJSON = false
        @State private var isImporting = false
        @State private var importLoader = ImportFileLoader()
        @State private var dropTargeted = false
        @State private var sourceInspectorVisible = false
        @State private var fileError: FileProblem?
        @State private var isExportingJSON = false

        var body: some View {
            HStack(spacing: 0) {
                SidebarView(model: model)
                    // A run elsewhere, paused, leaves the scene to edit for a rerun.
                    .disabled(
                        model.sweep.isActive
                            || (model.remoteRun?.isActive == true && model.remoteRun?.paused != true)
                    )
                    .frame(width: 310)
                Divider()
                VStack(spacing: 0) {
                    Viewport(model: model)
                        .dropDestination(for: URL.self) { urls, _ in
                            guard !model.sweep.isActive, urls.count == 1, !importLoader.isLoading,
                                importLoader.result == nil,
                                model.inspectedImport == nil
                            else { return false }
                            importLoader.load(urls[0])
                            return true
                        } isTargeted: {
                            dropTargeted = $0
                        }
                        .overlay {
                            if dropTargeted {
                                RoundedRectangle(cornerRadius: 12).stroke(.tint, lineWidth: 3)
                                    .overlay {
                                        Label(
                                            "Drop an OBJ, STL or IFC model, or a DXF or SVG plan",
                                            systemImage: "square.and.arrow.down"
                                        )
                                        .font(.title2)
                                        .viewportCard(padding: 16)
                                    }
                                    .padding(12).allowsHitTesting(false)
                            }
                        }
                        .overlay(alignment: .top) {
                            if importLoader.isLoading {
                                HStack(spacing: 10) {
                                    ProgressView().controlSize(.small)
                                    Text("Reading and checking \(importLoader.filename)…")
                                    Button("Cancel") { importLoader.cancel() }.keyboardShortcut(
                                        .cancelAction)
                                }
                                .viewportCard()
                                .padding(12)
                            }
                        }
                        .overlay(alignment: .topLeading) { StatusOverlay(model: model).padding(12) }
                        .overlay(alignment: .top) {
                            if let remote = model.remoteRun {
                                RemoteRunOverlay(model: model, remote: remote).padding(12)
                            }
                        }
                        .overlay(alignment: .bottomLeading) {
                            ImportSelectionHint(model: model).padding(12).allowsHitTesting(false)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            VStack(alignment: .trailing, spacing: 8) {
                                if model.structureSummary != nil { DamageLegendView() }
                                if model.thermalSpec != nil, let quantity = model.renderSettings.thermal {
                                    ThermalLegendView(quantity: quantity)
                                } else {
                                    LegendView(settings: model.renderSettings)
                                }
                            }
                            .padding(12)
                        }
                        .overlay(alignment: .bottom) {
                            if let message = model.errorMessage {
                                Label {
                                    Text(message).textSelection(.enabled)
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: 560)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(.red.opacity(0.88), in: .rect(cornerRadius: 10))
                                .foregroundStyle(.white)
                                .padding(.bottom, 16)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    TimelineBar(model: model)
                    Divider()
                    GaugeChartView(model: model)
                        .frame(height: 230)
                }
                if model.showsChargeMarking {
                    Divider()
                    ChargeMarkingView(model: model, marking: model.chargeMarking).frame(width: 300)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button("Open Project…", systemImage: "folder") {
                        NSDocumentController.shared.openDocument(nil)
                    }
                    .help("Open a BombCAD project in its own window")
                    Button("Save Project", systemImage: "square.and.arrow.down") {
                        NSApp.sendAction(#selector(NSDocument.save(_:)), to: nil, from: nil)
                    }
                    .help("Save this project; named projects also autosave")
                    Menu {
                        Button("Save As…") {
                            NSApp.sendAction(#selector(NSDocument.saveAs(_:)), to: nil, from: nil)
                        }
                        Divider()
                        Button("Import Layout JSON…") { isImportingJSON = true }
                        Button("Export Layout JSON…") { isExportingJSON = true }
                        Divider()
                        Button("Export for Rendering…") { model.showsRenderExport = true }
                    } label: {
                        Label("More File Actions", systemImage: "ellipsis.circle")
                    }
                    .help("Save As, import or export a layout JSON, or export for rendering")
                    Button(
                        importLoader.isLoading ? "Checking Model…" : "Import Model…", systemImage: "cube.box"
                    ) {
                        isImporting = true
                    }.disabled(importLoader.isLoading || model.sweep.isActive)
                        .help(
                            "Open one OBJ, STL or IFC model or a DXF or SVG floor plan, or drop it into the viewport (⇧⌘I)."
                        )
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Toggle("Place Charge", systemImage: "scope", isOn: $model.isPlacingCharge)
                        .help("Click the ground in the view to move the charge")
                    if let remote = model.remoteRun, remote.isActive {
                        Button(
                            remote.paused ? "Resume" : "Pause",
                            systemImage: remote.paused ? "play.fill" : "pause.fill"
                        ) { model.toggleRemotePause() }
                        .disabled(remote.phase != .running)
                        .help(
                            remote.paused
                                ? "Let the run on \(remote.macName) go on (Space)"
                                : "Pause the run on \(remote.macName); the scene can then be edited and run again (Space)"
                        )
                        Button("Stop", systemImage: "stop.fill") { model.stopRemoteRun() }
                            .help("Stop the run on \(remote.macName)")
                    } else {
                        Button(
                            model.isRunning ? "Pause" : "Run",
                            systemImage: model.isRunning ? "pause.fill" : "play.fill"
                        ) {
                            model.toggleRun()
                        }
                        .disabled(model.isLoadingInputs || model.isPreparingImports || model.sweep.isActive)
                        .help(
                            model.runHost.map {
                                "Run the simulation on \(NearbyWorkers.name(of: $0)) and watch it here (Space)"
                            }
                                ?? "Run or pause the simulation (Space)")
                    }
                    Button("Reset", systemImage: "arrow.counterclockwise") { model.reset() }
                        .help("Return to the moment before detonation (⌘R)")
                    Button("Help", systemImage: "questionmark.circle") { openWindow(id: "help") }
                        .help("Open BombCAD Help")
                }
            }
            .onChange(of: model.settings) { model.settingsChanged() }
            .fileImporter(isPresented: $isImportingJSON, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    let imported = try ProjectDocument.read(from: url)
                    newDocument(ProjectFile(project: imported))
                } catch {
                    fileError = FileProblem("The layout could not be imported", error)
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [
                    UTType(filenameExtension: "obj") ?? .data, UTType(filenameExtension: "stl") ?? .data,
                    UTType(filenameExtension: "ifc") ?? .data, UTType(filenameExtension: "dxf") ?? .data,
                    .svg,
                ]
            ) { result in
                guard case .success(let url) = result else { return }
                importLoader.load(url)
            }
            .onChange(of: importLoader.failureID) {
                if let error = importLoader.error {
                    fileError = FileProblem(title: "The model could not be opened", message: error)
                }
            }
            // File ▸ Import Model…
            .onChange(of: model.requestsModelImport) {
                guard model.requestsModelImport else { return }
                model.requestsModelImport = false
                if !importLoader.isLoading, !model.sweep.isActive { isImporting = true }
            }
            .sheet(
                item: Binding(
                    get: { model.inspectedImport }, set: { if $0 == nil { model.inspectedImportID = nil } }),
                onDismiss: { sourceInspectorVisible = false }
            ) { imported in
                if imported.source.buildingSourceData != nil {
                    IFCImportFlow(
                        mesh: imported.source, filename: imported.name, existing: imported, model: model)
                } else {
                    ModelImportView(
                        mesh: imported.source, filename: imported.name, existing: imported, model: model)
                }
            }
            .sheet(
                item: Binding(
                    get: {
                        model.inspectedImport == nil && !sourceInspectorVisible ? importLoader.result : nil
                    },
                    set: { if $0 == nil { importLoader.dismissResult() } }),
                onDismiss: { importLoader.presentationDismissed() }
            ) { loaded in
                if let building = loaded.building {
                    IFCImportFlow(prepared: building, filename: loaded.filename, model: model)
                } else if let plan = loaded.plan {
                    FloorPlanImportFlow(drawing: plan, filename: loaded.filename, model: model)
                } else if let mesh = loaded.inspection?.validatedMesh {
                    ModelImportView(mesh: mesh, filename: loaded.filename, model: model)
                } else if let inspection = loaded.inspection {
                    ImportRecoveryView(filename: loaded.filename, inspection: inspection) { url in
                        importLoader.retryAfterDismissal(url)
                    }
                }
            }
            .sheet(isPresented: $model.showsRenderExport) { RenderExportView(model: model) }
            .sheet(isPresented: $model.showsProtectivePlanner) {
                ProtectionPlannerView(model: model, planner: model.protectionPlanner)
            }
            .sheet(isPresented: $model.showsBudgetPlanner) {
                BudgetPlannerView(model: model, planner: model.budgetPlanner)
            }
            .sheet(isPresented: $model.showsChargeInference) {
                ChargeInferenceView(model: model, inference: model.chargeInference)
            }
            .onChange(of: model.inspectedImportID) {
                if model.inspectedImportID != nil { sourceInspectorVisible = true }
            }
            .onDisappear { importLoader.cancel() }
            .fileExporter(
                isPresented: $isExportingJSON, item: ScenarioDocument(scenario: model.settings.scenario),
                contentTypes: [.json], defaultFilename: model.settings.scenario.name
            ) { result in
                if case .failure(let error) = result {
                    fileError = FileProblem("The layout could not be exported", error)
                }
            }
            .alert(
                fileError?.title ?? "",
                isPresented: Binding(get: { fileError != nil }, set: { if !$0 { fileError = nil } }),
                presenting: fileError
            ) { _ in
                Button("OK") { fileError = nil }
            } message: { problem in
                Text(problem.message)
            }
        }

    }

    /// The 3D view, a drawing assistive apps cannot read: a summary of the scene for them, and the
    /// camera's moves as its actions (also in View ▸ Camera, with their keys).
    private struct Viewport: View {
        let model: SimulationModel

        var body: some View {
            MetalView(model: model)
                .accessibilityElement()
                .accessibilityLabel("3D view")
                .accessibilityValue(model.viewportSummary)
                .accessibilityHint("Drag to orbit, Shift-drag to pan, pinch or scroll to zoom.")
                .accessibilityAddTraits(.allowsDirectInteraction)
                .accessibilityAction(named: "Orbit left") { model.orbitCamera(.left) }
                .accessibilityAction(named: "Orbit right") { model.orbitCamera(.right) }
                .accessibilityAction(named: "Orbit up") { model.orbitCamera(.up) }
                .accessibilityAction(named: "Orbit down") { model.orbitCamera(.down) }
                .accessibilityAction(named: "Zoom in") { model.zoomCamera(in: true) }
                .accessibilityAction(named: "Zoom out") { model.zoomCamera(in: false) }
                .accessibilityAction(named: "Reset camera") { model.resetCamera() }
        }
    }

    /// Time and playback state, drawn over the viewport.
    private struct StatusOverlay: View {
        let model: SimulationModel

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text("t = \(model.time * 1000, format: .number.precision(.fractionLength(1))) ms")
                    .font(.system(.title2, design: .rounded).monospacedDigit().weight(.semibold))
                Text(model.isPreparingImports ? "Resampling imported geometry…" : statusLine)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
            .viewportCard()
            .accessibilityElement(children: .combine)
        }

        private var statusLine: String {
            if let remote = model.remoteRun, remote.isActive { return "Running on \(remote.macName)" }
            if model.isRunning, model.stats.slowMotion > 0 {
                return "\(Int(model.stats.slowMotion.rounded()))× slower than real time"
            }
            if model.time == 0 { return "Ready" }
            return model.time >= model.duration - 1e-9 ? "Finished · \(model.stepCount) steps" : "Paused"
        }
    }

    /// Colour scale for the field painted on the ground and blocks.
    private struct LegendView: View {
        let settings: RenderSettings

        // Matches `heat` in Render.metal.
        private static let stops: [Color] = [
            Color(red: 0.05, green: 0.04, blue: 0.22), Color(red: 0.30, green: 0.07, blue: 0.50),
            Color(red: 0.67, green: 0.14, blue: 0.42), Color(red: 0.92, green: 0.33, blue: 0.16),
            Color(red: 0.99, green: 0.68, blue: 0.10), Color(red: 0.99, green: 0.98, blue: 0.70),
        ]

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(settings.mode.title) (\(settings.mode.unit))")
                    .font(.caption.weight(.semibold))
                LinearGradient(colors: Self.stops, startPoint: .leading, endPoint: .trailing)
                    .frame(width: 220, height: 10)
                    .clipShape(.rect(cornerRadius: 3))
                HStack {
                    ForEach(ticks.indices, id: \.self) { index in
                        Text(ticks[index])
                        if index < ticks.count - 1 { Spacer() }
                    }
                }
                .font(.caption2.monospacedDigit())
                .frame(width: 220)
            }
            .viewportCard()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Colour scale: \(settings.mode.title) (\(settings.mode.unit))")
            .accessibilityValue(
                "Logarithmic, from \(ticks.first ?? "") in dark purple to \(ticks.last ?? "") in pale yellow")
        }

        /// Labels at each decade of the logarithmic scale, lowest first.
        private var ticks: [String] {
            let top = Double(settings.surfaceScale)
            let decades = Int(settings.decades)
            return (0...decades).map { step in
                let value = top / pow(10, Double(decades - step))
                return value >= 10 ? String(format: "%.0f", value) : String(format: "%.1f", value)
            }
        }
    }

    /// Colour scale for the thermal radiation painted on the ground and blocks.
    private struct ThermalLegendView: View {
        let quantity: ThermalQuantity

        // Matches `glow` in Render.metal.
        private static let stops: [Color] = [
            Color(red: 0.30, green: 0.04, blue: 0.07), Color(red: 0.62, green: 0.08, blue: 0.06),
            Color(red: 0.91, green: 0.32, blue: 0.07), Color(red: 0.99, green: 0.67, blue: 0.17),
            Color(red: 1.00, green: 0.96, blue: 0.78),
        ]

        var body: some View {
            if quantity == .ignition { ignition } else { scale }
        }

        /// Two swatches, at the shades `ThermalQuantity.ignitionShade` gives.
        private var ignition: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ignition so far, illustrative").font(.caption.weight(.semibold))
                ForEach(
                    [
                        (Self.stops[2], "Hot enough to ignite under steady heating"),
                        (Self.stops[4], "Past a short pulse's ignition fluence"),
                    ], id: \.1
                ) {
                    colour, label in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(colour).frame(width: 14, height: 10)
                        Text(label).font(.caption2)
                    }
                }
                Text("Test thresholds for combustible surfaces, not a fire model: nothing spreads or burns.")
                    .font(.caption2).foregroundStyle(.secondary).frame(width: 220, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .viewportCard()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Colour key: ignition so far, illustrative")
            .accessibilityValue(
                "Orange: hot enough to ignite under steady heating. Pale yellow: past a short pulse's ignition fluence. Test thresholds for combustible surfaces, not a fire model: nothing spreads or burns."
            )
        }

        private var scale: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(quantity.title) so far (\(quantity.unit))")
                    .font(.caption.weight(.semibold))
                LinearGradient(colors: Self.stops, startPoint: .leading, endPoint: .trailing)
                    .frame(width: 220, height: 10)
                    .clipShape(.rect(cornerRadius: 3))
                HStack {
                    ForEach(ticks.indices, id: \.self) { index in
                        Text(ticks[index])
                        if index < ticks.count - 1 { Spacer() }
                    }
                }
                .font(.caption2.monospacedDigit())
                .frame(width: 220)
            }
            .viewportCard()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Colour scale: \(quantity.title) so far (\(quantity.unit))")
            .accessibilityValue(
                "Logarithmic, from \(ticks.first ?? "") in dark red to \(ticks.last ?? "") in pale yellow")
        }

        /// Labels at each decade of the scale, lowest first.
        private var ticks: [String] { quantity.ticks }
    }

    /// Colour scale for the damage painted on the deformable structure.
    private struct DamageLegendView: View {
        // Matches `structureFragment` in Render.metal.
        private static let stops: [Color] = [
            Color(red: 0.80, green: 0.79, blue: 0.76), Color(red: 0.98, green: 0.82, blue: 0.25),
            Color(red: 0.93, green: 0.42, blue: 0.12), Color(red: 0.55, green: 0.06, blue: 0.08),
        ]

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("Structure: damage")
                    .font(.caption.weight(.semibold))
                LinearGradient(colors: Self.stops, startPoint: .leading, endPoint: .trailing)
                    .frame(width: 220, height: 10)
                    .clipShape(.rect(cornerRadius: 3))
                HStack {
                    Text("Sound")
                    Spacer()
                    Text("Failing")
                }
                .font(.caption2)
                .frame(width: 220)
            }
            .viewportCard()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Colour scale: structure damage")
            .accessibilityValue("From sound in light grey, through yellow and orange, to failing in dark red")
        }
    }

    private struct ImportSelectionHint: View {
        let model: SimulationModel
        var body: some View {
            if model.settings.scenario.importedModels?.contains(where: { $0.isAttached }) == true {
                Text(
                    model.isPlacingCharge
                        ? "Turn off Place Charge to select imported models."
                        : model.time > 0 || model.isRunning
                            ? "Reset the simulation to select imported models."
                            : "Click an imported model to edit its source, placement and material."
                )
                .font(.caption).frame(maxWidth: 350, alignment: .leading)
                .viewportCard(padding: 8)
            }
        }
    }
#endif
