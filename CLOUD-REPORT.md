# Cloud report: a spread of outcomes (emmettl/bombcad-work#120, stage 1)

Branch `cloud/outcome-spread-120`, from main at 540ce86b, 24 December 2026. Written on the Linux
cloud box: BlastModel and its tests were built and run here with Swift 6.4; the app (BombCAD target)
was **not** built, as it needs AppKit, SwiftUI and Metal. Its edited files pass `swiftc -parse` and
`swift format lint --strict` only.

## What's done

Two commits.

1. **The model (BlastModel, built and tested).** The full quick estimate's 100 draws of each glazed
   side's glass and each building's walls are now kept on request (`Prepared.look(spread:)`,
   `glassProbabilities(keepDraws:)`, a new `structureProbabilities(keepDraws:)` overload beside the
   unchanged one). `OutcomeSpread` ranks the draws by the glass, the walls or the glass thrown in,
   and picks five at the 10th to 90th, each with its draw's per-side glass, per-building walls,
   reach and yield, the explorer's colour codes, and plain words. A preview keeps none. The
   chances are unchanged with or without the draws (tested). Design note
   [docs/outcome-spread.md](docs/outcome-spread.md); a section in docs/explorer.md; a release-note
   fragment `docs/release-notes/next/outcome-spread.md`.
2. **The explorer (app, unbuilt).** On the Glass and Walls layers, "Show other ways it could go"
   colours the buildings by one picked draw, with a Mildest … Worst picker, "Show them in turn"
   (once a second, hidden under Reduce Motion) and the words. `SimulationModel.outcomeSpread` is
   filled by a full look and cleared with the chances; `ExplorerColouring.outcome` draws it. This
   commit can be dropped on its own if the Mac build or a look on screen finds it wanting.

## Test results

- New `OutcomeSpreadTests`: 5 tests pass.
- Touched suites re-run with the final code: OutcomeSpreadTests, FacadeGlassProbabilityTests,
  StructureChanceTests, ExplorerTests, ProtectionLiveTests and PreparedDistrictTests, 46 tests in 6
  suites, all pass (debug build, 55 s). The whole BlastModel suite was not re-run.
- `python3 Scripts/check-doc-links.py`: passes. `python3 Scripts/release-notes.py check`: passes.
- No Swift or Metal was built for the app. Frame cost and the cost of keeping the draws are to be
  timed on the Studio.

## Findings

- **The yield is nearly all of the spread.** On the made-up square (500 kg, 100 draws, the yield
  known to within ×1.5), windows break out to about 200 m in the mildest picked draw and 240 m in
  the worst, with walls damaged at 70 to 114 buildings; the picked draws' charges run from 0.66 to
  1.4 times the size given. With the yield known exactly the reach stays at about 220 m and walls
  are damaged at 86 to 97 buildings. The street behaves the same way (170–220 m, 305–448 buildings).
- **Discrepancy worth a decision:** the strengths and the surrogate's load scatter are drawn
  independently for each building and side, so across a district they cancel. A real estimate's
  error is largely shared at a given distance, so the chances' spread of district totals is likely
  too narrow when the yield is known. A shared load-error draw would fix that but changes the
  chances, so it is the user's call and is not done here.
- Within one draw, a side's glass and its walls take separate load-error draws (pre-existing), so
  they agree only through the yield and strengths. Left as it is; noted in the doc.

## Not done

- A generative model of whole outcomes (the issue's other reading) waits on the learned field
  (emmettl/bombcad-work#33).
- The close calls' refined buildings are not reflected in the outcomes.

## Round 2 (25 December 2026): a shared load error, as an option

- **Commit b4f54577** (on top, no history rewritten): `Uncertainty.sharedLoadLogSD`, set by
  `BOMBCAD_SHARED_LOAD_SD`, **0 by default**, at which the code path and the chances are unchanged.
  Above 0, (sd / band's peak scatter)² of each side's load-scatter variance comes from one
  district-wide normal per draw, the glass's and walls' alike; each side keeps its own spread.
  Three new tests (`SharedLoadErrorTests`) pass.
- **Its size:** no source gives the shared part directly (the leave-one-out scatter is bias and
  spread together, and the runs' biases were not recorded apart). The held-out runs' median peaks in
  docs/surrogate-first-look.md give a root mean square of 0.048–0.070 in the log: 0.06 taken as the
  evidence's value, 0.12 as a high case.
- **Measured** (square and street, 500 kg, 100 draws): with the yield known, 0.06 widens the
  district's glass spread about five-fold (reach about 220 m in each → 200–230 m on the square) and
  0.12 about nine-fold; with the yield within ×1.5, 13–14% and 40–44% wider. Each side's chances move
  0.006–0.011 on average, a third or less of what a change of random seed does (0.017–0.024); the
  walls' expected count falls 0.4–0.9% at 0.06 and 1.6–2.4% at 0.12. Table in
  docs/outcome-spread.md.
- **Recommendation:** if adopted, 0.06. A change of default would move the chances' digits, so it
  lands with the full check; the live response needs no retraining. The default is Louis's call.
- Touched suites re-run with it off: 49 tests in 7 suites pass (glass, walls, explorer, protections, prepared district, spread, shared error).

## Round 3 (25 December 2026): the shared load error on by default at 0.06

- Louis chose 0.06 as the default on 25 December 2026. `Uncertainty.sharedLoadDefault = 0.06`;
  `BOMBCAD_SHARED_LOAD_SD=0` turns it off. Own commit on top; release-note fragment
  `shared-load-error.md`; the outcome-spread fragment's figures updated.
- **The whole BlastModel suite passes with it on: 1,120 tests in 228 suites** (debug build on
  Linux, 29 minutes). No test pinned the old chances' digits.
- For the Studio: the chances' digits change, so this lands with `make ship ARGS=--full`, not the
  bit-identical digests. The app was not built here.
