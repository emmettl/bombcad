# Interface polish: report

Branch `cloud/ui-polish`, from main at `7c3bb632` (after 0.11.0). Built and checked on the Mac Studio.

## What was done

A pass for consistency across the app's windows, sheets and panels. The details, with what was
left alone and why, are in the [native interface review](docs/native-interface-review.md#interface-polish-2-january-2027);
the release-note fragment is `docs/release-notes/next/interface-polish.md`.

- Button titles use title capitals throughout (71 buttons, plus 3 with two titles); the docs and
  Help name them as they now read.
- One style for problems shown in place (`ErrorNote`, in the new `InterfaceStyle.swift`), used in
  twelve panels.
- One style for the cards over the 3D view (`viewportCard`); the error banner has a warning sign;
  the drop target uses the accent colour; the import's progress button is Cancel.
- The chart says "No samples yet" or "No gauges in this scene" instead of bare axes; its four
  buttons are two even columns.
- File alerts say what failed in the title and why in the message (`FileProblem`).
- Export Layout JSON… moved into the toolbar's More File Actions menu, beside Import Layout JSON….
- Settings has three tabs: General, Replay and Other Macs.
- Export for Rendering's title matches the other sheets.

One behaviour change: Restore Defaults no longer turns off **Share sweeps with these Macs**, which
is now in another tab. Everything else is wording, layout or styling.

## Test results

- Lint: `xcrun swift-format lint --strict --recursive Package.swift Sources Tests Scripts`, clean.
- `make build-strict`: no warnings.
- Offscreen captures, before and after: `InterfaceSnapshotTests` (panels, editingPanels,
  constrainedPanels, chargeInference, protectivePlanner, remainingPanels), passed both times. Each
  Settings tab is captured on its own now.
- The nine suites `check-affected` chose (AccessibilityLabelTests, AccessibilityTreeTests,
  ErrorBandTests, EvidentialStandingTests, QuarryFaceHandlingTests, RenderLayoutTests,
  RidgeCutSceneTests, StandingFingerprintTests, StandingRunTests), run with `swift test --filter`
  under `gpu-slot`: all passed, after the fix to `AccessibilityTreeTests` below. The first run had
  one failure there, "The main window", which is not this branch's.
- `make ci-test`: one failure, `test-split` `test_split_and_again`, which fails the same way on
  unchanged main (see Discrepancies).
- `python3 Scripts/check-doc-links.py`: passed.

## Discrepancies found

- **`swift format` cannot run through this Mac's `~/.local/bin/swift` guard** when given
  arguments: `swift format lint --strict Package.swift` reports "error opening input file
  'format'", although `swift format --version` works. So `make lint`, `make format`, and therefore
  `make check-affected` and `make ship`, stop at lint on this Mac, and `Scripts/test-split.py`
  fails in `make ci-test`. It fails the same way on main. `xcrun swift-format` works and was used
  instead. The guard is host tooling outside the repository and was not changed.
- **"The main window" in `AccessibilityTreeTests` fails on main since `0d84e9cf`** (the solver
  built off the main thread): the test read the chart before its inputs loaded, so the gauges'
  readout rows were not there yet. It now awaits `inputsLoaded()`, as that commit did for other
  tests, and passes. This suite runs only where the test runner is trusted for accessibility, so it
  may not show in CI.
- The check's own run of the suites was replaced by running them by hand with `swift test
  --filter`, under `gpu-slot`, because the check stopped at lint. The Linux lane did not run; the
  change touches no BlastModel code.

## Not done

- The on-screen pass (toolbar, menus, the Settings window's tab bar, and the app's own save and
  open panels on macOS 27) needs access to drive a review copy of the app, which had not been
  granted when this was written.
