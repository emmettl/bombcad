import BlastCore
import Foundation
import simd

#if os(macOS)
    import SceneRender
#endif

// Dragging the charge, with a quick estimate on screen following it (emmettl/bombcad-work#34).
extension SimulationModel {
    /// The draws a preview takes while dragging, for the glass's chances and for the walls' and
    /// roofs': fewer than a full estimate's 100, so a frame stays near a second on a large district.
    static let previewDraws = (glass: 10, structure: 20)
    /// The outcomes a full look keeps of its draws (`OutcomeSpread`): five of 100, the 10th to the 90th.
    nonisolated static let spreadOutcomes = 5

    #if os(macOS)
        /// With Place Charge on, a press on the ground takes the drag: the charge follows the pointer
        /// and, if a quick estimate is on screen, so does it, as a preview; the scene is loaded again
        /// once the charge is let go.
        func beginDrag(ndc: SIMD2<Float>, aspectRatio: Float, modifiers: DragModifiers) -> Bool {
            // With a what-if's barrier to move, the drag takes the barrier (emmettl/bombcad-work#117).
            if dragsBarrier, quickEstimateWhatIf.barrier != nil, !isRunning, time == 0,
                let point = camera.groundPoint(ndc: ndc, aspectRatio: aspectRatio)
            {
                isDraggingBarrier = true
                estimateFollowsCharge = envelopeDamageIsEstimate && !envelopeDamage.isEmpty
                barrierGrab = SIMD2(point.x, point.y) - quickEstimateWhatIf.barrier!.centre
                return true
            }
            guard isPlacingCharge, !sweep.isActive, !isRunning, time == 0 else { return false }
            if case .gauge = selection { return false }
            guard let point = camera.groundPoint(ndc: ndc, aspectRatio: aspectRatio) else { return false }
            isDraggingCharge = true
            // A refinement under way is for where the charge was.
            cancelCloseCalls(status: "")
            closeCallRefined = nil
            refinedBuildings = []
            estimateFollowsCharge = envelopeDamageIsEstimate && !envelopeDamage.isEmpty
            moveDraggedCharge(to: point)
            return true
        }

        func drag(ndc: SIMD2<Float>, aspectRatio: Float, modifiers: DragModifiers) {
            if isDraggingBarrier, let point = camera.groundPoint(ndc: ndc, aspectRatio: aspectRatio) {
                moveBarrier(to: SIMD2(point.x, point.y) - barrierGrab)
                return
            }
            guard isDraggingCharge, let point = camera.groundPoint(ndc: ndc, aspectRatio: aspectRatio) else {
                return
            }
            moveDraggedCharge(to: point)
        }

        func endDrag() {
            if isDraggingBarrier {
                isDraggingBarrier = false
                // The full estimate for where it was let go.
                if estimateFollowsCharge { requestLook(preview: false) }
                return
            }
            guard isDraggingCharge else { return }
            isDraggingCharge = false
            // Loaded again once, now, and recorded as one edit; the preview kept on screen meanwhile.
            // Without previews on the way, one for the place let go at, kept over the reload.
            if estimateFollowsCharge, !previewsWhileDragging { requestLook(preview: true) }
            restoresFollowedLook = estimateFollowsCharge
            settingsChanged()
            if estimateFollowsCharge { requestLook(preview: false) }
        }

    #endif

    /// Moves the what-if's barrier's middle to `point` on the plan, snapped to a quarter metre: a
    /// preview follows while it is dragged, the full estimate once it is let go (`endDrag`).
    func moveBarrier(to point: SIMD2<Float>) {
        guard var barrier = quickEstimateWhatIf.barrier else { return }
        let snapped = (point * Float(4)).rounded(.toNearestOrEven) / Float(4)
        guard snapped != barrier.centre else { return }
        barrier.centre = snapped
        // Set without its usual preview and estimate: a preview alone while dragged.
        barrierMoving = true
        quickEstimateWhatIf.barrier = barrier
        barrierMoving = false
        if isDraggingBarrier {
            if estimateFollowsCharge { requestLook(preview: true) }
        } else {
            estimateChoiceChanged()
        }
    }

    /// Moves the charge to `point` on the ground, snapped as a click places it; a preview follows.
    private func moveDraggedCharge(to point: SIMD3<Float>) {
        let size = settings.scenario.domainSize
        // Snap to 0.25 m so the charge stays aligned with every grid resolution.
        let snapped = (point * Float(4)).rounded(.toNearestOrEven) / Float(4)
        let x = min(max(snapped.x, 1), size.x - 1)
        let y = min(max(snapped.y, 1), size.y - 1)
        guard x != settings.chargePosition.x || y != settings.chargePosition.y else { return }
        settings.chargePosition.x = x
        settings.chargePosition.y = y
        if estimateFollowsCharge, previewsWhileDragging { requestLook(preview: true) }
    }

    /// What a preview works out: only what the view is coloured by.
    var previewParts: FacadeLoadSurrogate.Prepared.Parts {
        // The people hurt and the fire follow a drag on the glass's chances alone, their largest part.
        envelopeColouring.isChance || envelopeColouring == .peopleHurt || envelopeColouring == .fire
            ? .glass : envelopeColouring.isStructure ? .structure : .damage
    }

    /// Asks for a look at the scene with the charge where it is now: a preview while dragging,
    /// or the full estimate. One is worked out at a time, away from the main thread; while it is,
    /// only the latest place asked for waits (a full look is not displaced by a preview).
    func requestLook(preview: Bool) {
        if !preview || lookWaiting?.preview != false {
            lookWaiting = (settings.chargePosition, preview)
        }
        startWaitingLook()
    }

    private func startWaitingLook() {
        guard !lookInFlight, let waiting = lookWaiting else { return }
        lookWaiting = nil
        // The scene as the what-if builds it (emmettl/bombcad-work#113): a copy, the project unchanged.
        let whatIf = quickEstimateWhatIf
        var base = settings.scenario
        base.charge.position = .zero
        let scenario = whatIf.applied(to: settings.scenario)
        let cellSize = settings.resolution.cellSize
        // The district laid out once for every place of the charge: the scene without it.
        var layout = scenario
        layout.charge.position = .zero
        let incidence = surrogateTerms.coefficients.incidence
        let reading = facadeReading
        // Laid out alike whatever its charge's size and its buildings' construction: a what-if or a
        // new size takes the same layout, built anew (`withConstructions`), not laid out again.
        // A barrier moved, or another fixed block, takes the same layout with its raster laid out
        // again (`withBlocks`, emmettl/bombcad-work#117).
        func shape(_ scene: Scenario) -> Scenario {
            var scene = scene
            scene.envelopeConstructions = nil
            scene.charge.mass = 1
            scene.boxes = []
            return scene
        }
        let known = preparedDistrict.flatMap { district -> FacadeLoadSurrogate.Prepared? in
            guard district.cellSize == cellSize, district.prepared.raster.incidence == incidence,
                shape(district.scene) == shape(layout)
            else { return nil }
            let blocked =
                district.scene.boxes == layout.boxes
                ? district.prepared : district.prepared.withBlocks(layout.boxes)
            return district.scene.envelopeConstructions == layout.envelopeConstructions
                ? blocked : blocked.withConstructions(of: layout)
        }
        let parts: FacadeLoadSurrogate.Prepared.Parts = waiting.preview ? previewParts : .all
        let within = quickEstimateYieldWithin
        let draws = Self.previewDraws
        // The learned field model, if asked for: its network loaded once, its plan of the district
        // laid out once for every place of the charge.
        let learnedWanted = quickEstimateLearnedPeaks
        let terms = surrogateTerms
        let weightsURL = learnedWeightsURL
        // Field model 2's second file, the levels network, if it is there.
        let levelsURL = learnedLevelsURL
        let loaded = learnedNetwork.flatMap { $0.url == weightsURL && $0.levelsURL == levelsURL ? $0 : nil }
        let knownNetwork = loaded?.network
        let knownLevels = loaded?.levels
        let knownEstimator = learnedEstimator.flatMap {
            $0.scene == layout && $0.estimator.network === (knownLevels ?? knownNetwork) ? $0.estimator : nil
        }
        // The learned response, if asked for and the learned field model is off (its strips draw a
        // scatter of their own, which the response was not trained on): built once.
        let liveWanted = waiting.preview && dragPreviewPath == .learned && !learnedWanted
        let knownLive = liveModel
        let liveTried = liveModelProblem != nil
        let leavesUntrained = liveLeavesUntrainedToCPU
        lookInFlight = true
        estimatingEnvelopeDamage = true
        if !waiting.preview { envelopeDamageStatus = "Estimating…" }
        Task { [weak self] in
            let (prepared, look, estimator, problem, networks, live, liveProblem) = await Task.detached(
                priority: .userInitiated
            ) {
                // The previews' kept responses grow with each place: begun again past a few
                // hundred thousand.
                let prepared =
                    (known.flatMap { $0.memo.misses < 400_000 ? $0 : nil }
                    ?? FacadeLoadSurrogate.Prepared(scene: scenario, cellSize: cellSize, incidence: incidence))
                    .reading(reading)
                var estimator: LearnedField.Estimator?
                var problem: String?
                var networks: (LearnedFieldNetwork, LearnedFieldNetwork?)?
                if learnedWanted {
                    if let knownEstimator, let knownNetwork {
                        estimator = knownEstimator
                        networks = (knownNetwork, knownLevels)
                    } else if !FileManager.default.fileExists(atPath: weightsURL.path) {
                        problem =
                            "No learned field model's weights at \(weightsURL.path): the estimate is the surrogate's alone."
                    } else {
                        do {
                            // Field model 2 with both files; field model 1 with the ground floor's alone.
                            let network = try knownNetwork ?? LearnedFieldNetwork(contentsOf: weightsURL)
                            let levels = try levelsURL.map {
                                try knownLevels ?? LearnedFieldNetwork(contentsOf: $0)
                            }
                            estimator = LearnedField.optionEstimator(
                                scene: scenario, ground: network, groundFile: weightsURL.lastPathComponent,
                                levels: levels, levelsFile: levelsURL?.lastPathComponent ?? "")
                            networks = (network, levels)
                        } catch {
                            problem = "\(error) The estimate is the surrogate's alone."
                        }
                    }
                }
                // Nine times in ten within the factor: 1.645 standard deviations of its logarithm.
                let logSD = log(within) / 1.645
                let samples =
                    !waiting.preview
                    ? 100 : parts == .glass ? draws.glass : draws.structure
                var uncertainty = FacadeLoadSurrogate.Uncertainty(
                    yieldLogSD: logSD, loadScatter: terms.loadScatter, samples: samples)
                // A preview's few yields spread evenly, not drawn: drawn, they share one error.
                uncertainty.stratified = waiting.preview
                var live = knownLive
                var liveProblem: String?
                if liveWanted, live == nil, !liveTried {
                    (live, liveProblem) = Self.makeLiveModel()
                }
                var liveLook: FacadeLoadSurrogate.Prepared.Look?
                if liveWanted, let live {
                    do {
                        liveLook = try prepared.livePreview(
                            charge: waiting.charge, mass: Double(scenario.charge.mass),
                            uncertainty: uncertainty,
                            parts: parts, terms: terms, model: live, leavesUntrainedToCPU: leavesUntrained)?
                            .look
                        if liveLook == nil {
                            liveProblem =
                                LiveResponse.judges(mass: Double(scenario.charge.mass))
                                ? "The learned response was not trained on every building's construction or glazing here: the preview is the SDOF's."
                                : "The learned response judges a charge, and there is none here: the preview is the SDOF's."
                        } else {
                            // What lies outside its training is left to the SDOF (emmettl/bombcad-work#118).
                            liveProblem = liveLook?.untrainedNote
                        }
                    } catch {
                        liveProblem = "The learned response failed (\(error)): the preview is the SDOF's."
                    }
                }
                let look =
                    liveLook
                    ?? prepared.look(
                        charge: waiting.charge, mass: Double(scenario.charge.mass),
                        constructions: { scenario.envelopeConstruction(for: $0) },
                        uncertainty: uncertainty,
                        preview: waiting.preview, parts: parts, learned: estimator, terms: terms,
                        spread: waiting.preview ? 0 : Self.spreadOutcomes)
                return (prepared, look, estimator, problem, networks, live, liveProblem)
            }.value
            guard let self else { return }
            self.lookInFlight = false
            if let live { self.liveModel = live }
            if liveWanted { self.liveModelProblem = liveProblem }
            self.preparedDistrict = (layout, cellSize, prepared)
            if let estimator, let networks {
                self.learnedNetwork = (weightsURL, networks.0, levelsURL, networks.1)
                self.learnedEstimator = (layout, estimator)
            }
            self.learnedPeaksStatus =
                !learnedWanted
                ? ""
                : problem ?? look.learnedError.map { "\($0) The estimate is the surrogate's alone." }
                    ?? String(
                        format: networks?.1 != nil
                            ? "Learned field model 2's peak at %d façade strips, the ground floor's and the storeys' above, in %.2f s; roofs and the impulse from the surrogate."
                            : "Learned field model's peak at %d ground-floor façade strips, in %.2f s; roofs, upper storeys and the impulse from the surrogate.",
                        look.learnedStrips, look.learnedSeconds)
            self.estimatingEnvelopeDamage = self.lookWaiting != nil
            // Shown only for the scene as it is now, and the what-if, before any run.
            var now = self.settings.scenario
            now.charge.position = .zero
            if now == base, self.quickEstimateWhatIf == whatIf, self.settings.chargePosition == look.charge,
                self.stepCount == 0,
                self.settings.scenario.charge.mass == scenario.charge.mass
            {
                self.followedLook = (self.settings.scenario, look, parts)
                self.applyLook(look, parts: parts)
                // The close calls are run on the project's own scene, not a what-if's.
                if !waiting.preview, whatIf.isEmpty { self.refineCloseCalls(look) }
            } else if !waiting.preview, self.lookWaiting == nil {
                self.envelopeDamageStatus = ""
            }
            self.startWaitingLook()
        }
    }

    /// A control held that the quick estimate follows live (emmettl/bombcad-work#113): the charge's
    /// size slider. While it is held the scene is not loaded again and each change makes a preview
    /// (`adjustedEstimate`); let go, the scene is loaded once and the full estimate made, as a drag's.
    func beginAdjustingEstimate() {
        guard !isAdjustingEstimate else { return }
        isAdjustingEstimate = true
        estimateFollowsAdjustment = envelopeDamageIsEstimate && !envelopeDamage.isEmpty && stepCount == 0
    }

    /// A change while a control is held: a preview, if an estimate is on screen.
    func adjustedEstimate() {
        if isAdjustingEstimate, estimateFollowsAdjustment { requestLook(preview: true) }
    }

    func endAdjustingEstimate() {
        guard isAdjustingEstimate else { return }
        isAdjustingEstimate = false
        restoresFollowedLook = estimateFollowsAdjustment
        settingsChanged()
        if estimateFollowsAdjustment { requestLook(preview: false) }
    }

    /// A what-if or the yield's spread changed: a preview at once, then the full estimate, if one is
    /// on screen.
    func estimateChoiceChanged() {
        guard envelopeDamageIsEstimate, !envelopeDamage.isEmpty, stepCount == 0, !isDraggingCharge else {
            return
        }
        requestLook(preview: true)
        requestLook(preview: false)
    }

    /// The learned response for the drag preview: the app's own weights, on the GPU, else on the CPU,
    /// with the ranges they were trained over, so that what lies outside them is left to the SDOF
    /// (emmettl/bombcad-work#118); or why there is none.
    nonisolated static func makeLiveModel() -> (LiveResponse.Model?, String?) {
        guard let weights = LiveResponse.Weights.builtIn else {
            return (nil, "This build has no learned response: the preview is the SDOF's.")
        }
        let ranges = LiveResponse.TrainingRanges.forBuiltInWeights
        if let engine = try? LiveDragGPU(weights: weights) {
            return (LiveResponse.Model(weights: weights, engine: engine, ranges: ranges), nil)
        }
        return (
            LiveResponse.Model(
                weights: weights, engine: LiveResponse.CPUEngine(weights: weights), ranges: ranges),
            nil
        )
    }

    /// Shows `look`: the parts it worked out replace the estimate's; the rest stay until a full
    /// look replaces them, and a preview says so.
    func applyLook(_ look: FacadeLoadSurrogate.Prepared.Look, parts: FacadeLoadSurrogate.Prepared.Parts) {
        if parts.contains(.damage) { envelopeDamage = look.damage }
        // A preview's few draws are not the estimate's: its spread waits for the full look.
        if parts.contains(.glass) { outcomeSpread = look.preview ? nil : look.spread }
        if parts.contains(.glass) { envelopeGlassChances = look.glass }
        if parts.contains(.structure) { envelopeStructureChances = look.structure }
        envelopeDamageIsEstimate = true
        envelopeEstimateIsPreview = look.preview
        if look.preview, let engine = look.learnedResponse {
            envelopeDamageStatus = String(
                format:
                    "Preview while dragging, %.0f ms: each building side judged by its component nearest the charge, through the learned response on the %@ (illustrative). The full estimate follows when you let go.",
                look.totalSeconds * 1000, engine)
            if let note = look.untrainedNote { envelopeDamageStatus += " " + note }
        } else if look.preview {
            envelopeDamageStatus = String(
                format:
                    "Preview while dragging, %.1f s: each building side judged by its component nearest the charge, %@. The full estimate follows when you let go.",
                look.totalSeconds,
                parts == .glass
                    ? "the glass's chances alone, \(Self.previewDraws.glass) draws"
                    : parts == .structure
                        ? "the walls' and roofs' chances alone, \(Self.previewDraws.structure) draws"
                        : "the damage alone")
            if let note = look.untrainedNote { envelopeDamageStatus += " " + note }
        } else {
            envelopeLoads = look.estimate.loads
            envelopeDamageStatus = String(
                format: "Quick estimate in %.1f s: not a run. Run the scene for its damage.",
                look.totalSeconds)
            if look.learnedStrips > 0 {
                envelopeDamageStatus +=
                    learnedNetwork?.levels != nil
                    ? " Façade peaks from the learned field model 2 (illustrative)."
                    : " Ground-floor façade peaks from the learned field model (illustrative)."
            }
            if look.estimate.outsideFit > 0 {
                envelopeDamageStatus += String(
                    format:
                        " %d of %d components lie nearer or further than the distances it was fitted over: their loads are extrapolated.",
                    look.estimate.outsideFit, look.estimate.loads.count)
            }
            if look.estimate.outsideCells > 0 {
                envelopeDamageStatus += String(
                    format:
                        " %d of %d components are judged on cells finer or coarser, for this charge, than those it was fitted over: their loads are extrapolated.",
                    look.estimate.outsideCells, look.estimate.loads.count)
            }
            // The close calls refined for this scene, back in place over it.
            mergeRefinedCloseCalls()
        }
        if !quickEstimateWhatIf.isEmpty {
            envelopeDamageStatus += " What if: \(quickEstimateWhatIf.label) (the project unchanged)."
        }
        // The people follow the glass's chances: a preview without them leaves the last ones.
        if parts.contains(.glass) {
            peopleUsesStructure = parts.contains(.structure)
            refreshPeople()
            // The fire too, drawn away from the main thread: a preview's few draws while dragging.
            requestFire()
        }
        applyEnvelopeDamageColours()
    }

    /// After the scene is loaded again (which clears every result), the estimate that followed the
    /// charge there, if it is still for this scene and place.
    func restoreFollowedLook() {
        guard restoresFollowedLook else { return }
        restoresFollowedLook = false
        guard let (scene, look, parts) = followedLook, settings.scenario == scene, stepCount == 0 else {
            return
        }
        applyLook(look, parts: parts)
    }
}
