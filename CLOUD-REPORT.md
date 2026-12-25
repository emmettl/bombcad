# Cloud report: the damage judgement's SDOF responses on the GPU, 25 December 2026

Branch `cloud/sdof-gpu`, built on `cloud/blast-engine-review` at 37ad473b (so it carries that
branch's eight commits, and its SDOF integrator with `lowestAfterPeak` and the sheeted roof rule
now the default). A cloud session on Linux: BlastModel and its tests were built and run here
(Swift 6.4); **BlastCore, the Metal kernel and the app were not built or run.** The Metal is only
syntax-checked (clang as OpenCL C++ with a shim), and its logic run on this CPU in float by
compiling the same source as C++.

The blast engine review's own report follows this one, unchanged.

## What it is

An opt-in, off by default: `BOMBCAD_SDOF_GPU=1` in the environment of `BombCAD`, `scenebench` or
`blastbench` answers the damage judgement's single-degree-of-freedom responses in batches on the
GPU, a thread each, stepped as `SDOFSystem.integrate` steps them but in float. Without it nothing
runs differently.

- `Sources/BlastModel/SDOFBatch.swift`: the engine protocol, the jobs packed as the kernel reads
  them, the answers turned back into `SDOFResponse`s (times from step counts in double, as the CPU
  measures them), and `SDOFBatch.judged`, which runs a judgement once collecting the systems and
  loads it asks for (each answered by a stand-in at rest), has the engine answer them, and runs it
  again on the answers. The walls' chances take one more round (a screening pass, then the draws).
  Anything left unanswered is integrated on the CPU, so the result is always whole.
- `Sources/BlastModel/EnvelopeSDOF.swift`: `SDOFSystem.stepping` (the substeps, h and step counts,
  taken out of `integrate` unchanged, so CPU and GPU take the same steps); the memo can collect, and
  a judgement's own memo sits over the caller's so stand-ins never reach a memo another thread may
  be using.
- Hooked in at `EnvelopeDamageAssessment.assess(loads:)` (the end-of-run judgement, the quick
  estimate's full look, threshold refinement, the budget) and `structureProbabilities` (the walls'
  and roofs' chances).
- `Sources/BlastCore/Shaders/SDOFBatch.metal` (its own library, like LiveDrag.metal) and
  `Sources/BlastCore/SDOFBatchGPU.swift` (longest jobs first, chunks of at most 32 M pressures, a
  command buffer each); `installIfRequested()` called at the start of the app, `scenebench` and
  `blastbench`.
- `Scripts/sdof_batch/host.cpp`: the kernel's source compiled as C++, for checking it without Metal.
- Brown's integral is kept over the peak stress, rescaled when the peak rises, not over the
  strength: (σ/S)ⁿ underflows float for a pane whose strength is set out of reach, which first gave
  equivalent stresses of 0. Found by the host check.
- `docs/performance.md`: a section under Districts, and the "Where the time goes" row.
- `Scripts/check-shader-mirrors.py`: SDOFBatch.metal is its own library. Both structs pair (112 and
  80 bytes).

## Test results (Linux)

- `swift test`, the whole BlastModel suite: **1,125 tests in 229 suites passed** (1,121 before plus
  four new), so the integrator's refactor changes nothing with the option off. The memo's last
  change was followed by the 55 tests of the SDOF, envelope, hazard, glass and prepared-district
  suites, which passed.
- `SDOFBatchTests.sameAnswersSameJudgement`: an engine answering with the CPU's own double gives a
  judgement and walls' chances identical to the bit, also when it answers only two jobs in three,
  and the caller's memo keeps the answers and no stand-in.
- `SDOFBatchTests.kernelInFloat` (with `BOMBCAD_SDOF_HOST_KERNEL` set to the built `host.cpp`): a row of
  eight blocks of every wall construction, roofs of sheeting and concrete, glazing plain,
  laminated and filmed, at 100, 500 and 2,000 kg:

  | Charge | Responses (brittle, yielded, cracked, lost) | Worst peak deflection | Worst equivalent stress | Levels, failures differing | Walls' chances |
  |---|---|---|---|---|---|
  | 100 kg | 429 (300, 19, 1, 67) | 2.7 × 10⁻⁵ | 1.5 × 10⁻⁶ | 0 of 168, 0 | same |
  | 500 kg | 414 (288, 57, 14, 135) | 2.5 × 10⁻⁵ | 8.3 × 10⁻⁷ | 0 of 168, 0 | same |
  | 2,000 kg | 392 (272, 72, 16, 193) | 2.3 × 10⁻⁵ | 9.7 × 10⁻⁷ | 0 of 168, 0 | same |

  Deflections relative to the larger of peak and rebound; stresses relative.
- Metal syntax check: no errors (the check catches a misspelt member when one is put in).
- `check-shader-mirrors.py`, its tests, the split tests, `check-affected` tests,
  `check-test-deadlines.py`, `check-doc-links.py`, `test-sdof.py`: pass. `swift format lint
  --strict` on the changed files: clean.

## What the Studio needs to do

1. Build (`make build-strict`): `SDOFBatchGPU.swift`, the BlastCore tests and the three
   `installIfRequested()` calls have never been compiled.
2. `swift test --filter SDOFBatchGPUTests`: the GPU against the CPU on the same row (expects peaks
   within 0.5% and at most one component in fifty judged otherwise; the host check saw none).
   `BOMBCAD_SDOF_GPU_TIMING=200000` adds a timing of 200,000 responses, GPU against all the cores.
3. Time the real thing with and without `BOMBCAD_SDOF_GPU=1`: `scenebench district-compare` on
   Beirut (the judgement's line, 40 to 50 s on the CPU in October) and `BombCAD live-bench` (the
   full estimate on let-go, 13.5 s). Compare the damage too: on a district a few components near a
   threshold may well fall the other side.
4. Watch for a GPU timeout on Beirut's batch (each chunk is one command buffer; split smaller if
   need be).

## Second and third pieces (same day)

**The moving cars and boxes: not done, and the first figure was wrong.** The survey quoted 62 ms a
step for their coupling against 16 ms for the air, but that was before the 18 October speed-up
(`docs/freestanding-objects.md`): in the car park the coupling now takes 155 s of a 771 s run,
about a fifth, and the objects only move in the experimental motion run, not in ordinary runs.
Its remap is a delicate conservative redistribution in BlastCore that cannot be run here at all.
Skipped on the coordinator's call (Louis told); it can be picked up later.

**The fireball for radiant heat: smaller than the survey said, and done for the app.** The survey's
"GPU waits 8.5 to 20 ms a frame" was also from before a fix: `BombCAD run` has had the GPU cut the
fireball out at each frame since autumn (0.03 to 0.05 ms a frame, `docs/distributed-computing.md`),
and the remaining work on the medium runs on the radiation's own queue, off the blast's path. What
was left on the CPU is the app's own run loop: its batches end by their steps just past each
millisecond, not at a time limit, so the GPU's cut-out (which writes only at a limit) never fired,
and `sendFireball` read the fireball from the state on the CPU, on the main thread, with the GPU
waiting; never measured.

- `FrameRequest.fireballAtAnyEnd`: the fireball's two extraction kernels (Extract.metal) write at
  the batch's end however it ended, and the host keeps them for that moment; the air slice still
  waits for a limit.
- The app's run loop (`SimulationModel+Running.swift`) asks for it on the batch aimed at the next
  frame, only with `BOMBCAD_APP_FIREBALL_GPU=1`; off by default nothing is asked and nothing
  changes. A batch that falls short leaves the frame to the CPU as before.
- A Mac test, `FrameExtractionTests.fireballAtAnyEnd`: a batch ended by its steps keeps the
  fireball and its cells (not the air), the same as the CPU's to a kelvin or a cell's edge on 99%
  of cells, as the existing tests judge them; and without the flag it keeps nothing, as before.
- Checked here: the Metal syntax-checks with no new errors (the joined solver library, against
  main's), and BlastModel builds. **Not built or run with Metal; the app not built.** On the
  Studio: build, run `FrameExtractionTests`, then a run in the app with radiant heat on, with and
  without the switch, and compare the main thread's time per frame and the thermal results.

## Limitations and open points

- **Its speed is not known.** The judgement's work other than the integration runs twice, and if
  it is a large share of the 40 to 50 s the gain is bounded by it.
- The glass's chances (`glassProbabilities`, their own pane tables) and responses outside a
  judgement stay on the CPU.
- Float, not double: the GPU may also fuse multiply-adds that the host check did not, so its last
  bits can differ from the host's too.
- No release-notes fragment: it is an environment switch for timing, not a change a user sees.
  Making it the default would be Louis's decision, after the Studio's numbers.

---

# Cloud report: blast engine review, 24 December 2026 (two rounds)

Branch `cloud/blast-engine-review`, from main at 540ce86b. A cloud session on Linux: BlastModel and
its tests were built and run here (Swift 6.4, `swift build --build-tests`, `swift test`); BlastCore,
Metal and the app were not built or run.

## What changed

**Fixed supports that yield** (`EnvelopePanel.fixedSupportsYield`, off by default;
`BOMBCAD_FIXED_SUPPORTS_YIELD` turns it on). A fixed reinforced concrete one-way strip or two-way
panel was elastic–perfectly plastic on the clamped stiffness up to its ultimate resistance. With
the option on it follows UFC 3-340-02 and Biggs (1964): clamped until the supports yield, then the
simply supported stiffness up to the same ultimate resistance.

- One-way strips: 384 E I / L⁴ to 12 M_N / L², then 384 E I / (5 L⁴) to r_u; K_E 307 E I / L⁴,
  where the clamped line is 25% stiffer (the October reference implementation's finding, still
  open on main).
- Two-way panels: the clamped plate to the moment at the middle of a long edge, then the simply
  supported plate to the yield line. A square panel's clamped line is about 1.8 times UFC's
  equivalent stiffness.
- Files: `Sources/BlastModel/EnvelopeComponentResistance.swift`,
  `Tests/BlastModelTests/FixedSupportsYieldTests.swift` (4 tests),
  `Scripts/reference/fixed_supports_yield.py` and its test (in `make ci-test`),
  `docs/building-envelopes.md` ("Fixed supports that yield"), a line in
  `docs/reference-calculations.md`.

It is an option, not a default, because defaults are the user's decision, and because the live
drag's learned response (`LiveResponse`) was trained on this SDOF: as the default it would need new
training data and retraining.

## Tests

- New suite "Fixed supports that yield": 4 of 4 pass on Linux.
- BlastModel's whole suite, option off: 1,116 tests in 227 suites pass (27 min on this box).
- BlastModel's whole suite, option on: 1,115 of 1,116 pass. The one failure is
  `EnvelopeDamageTests` "A building's walls give a range of levels…": the facing wall's fixed
  bound falls from moderate to none (see below). Expected with the option on; the test pins
  today's default.
- `python3 Scripts/reference/test-fixed-supports-yield.py`: 5 of 5 pass.
- `python3 Scripts/check-doc-links.py`: passes.
- `swift format lint --strict` on the two Swift files: clean.

Nothing here was built or run on a Mac: no BlastCore, no GPU tests, no `make check-affected`, no
digests. The option is off, so no shipped result should move; the Studio's `make ship` would
confirm that.

## Effect, estimated against the damage references

The 16 October summaries keep each concrete component's resistance, period, ductility, rotation
and load peak and impulse, not the histories. The script rebuilds each system and drives it with a
triangular pulse of that peak and impulse (which reproduces the recorded fixed rotations at a
median 0.93 for walls, 0.69 for roofs). Of the 34 walls past 0.1° of detailed rotation, as shares
of the detailed rotation:

| Fixed edges | Median | Quartiles |
|---|---|---|
| Recorded | 0.59 | 0.45–0.63 |
| Clamped line, triangle | 0.49 | 0.40–0.57 |
| Supports that yield, triangle | 0.60 | 0.51–0.76 |
| Simply supported, recorded | 1.19 | 0.93–1.38 |

It moves the stiff bound by a median 1.22 (up to 1.38) on walls that yield at their supports and
leaves elastic ones alone. That is about a fifth of the gap. **Discrepancy found:** most of the
remaining gap is elastic. Walls that never reach their supports' yield (all at 10 kg, side walls at
200–500 kg) still read about half the detailed rotation, so the shells' junctions are softer than
clamped. The reported range (fixed to simply supported) brackets the detailed buildings on most
walls; its fixed end is the unsafe side.

**Discrepancy found: levels can fall while rotations rise.** A concrete level needs ductility past
1, and ductility is the peak over X_E. The bilinear backbone lengthens X_E (about 1.8 times on a
square panel) more than the peak, so a panel whose supports have yielded but whose middle has not
reads none, as UFC's own measure says. On the damage references no level changes either way; in
the unit test above the facing wall's fixed bound drops from moderate to none. Grading by the
deflection at the supports' yield would keep it at moderate. Which measure to grade by is part of
the decision on the default.

## Other leads checked (read only)

- **Run cost and the refinement ceiling** (October review-2 item 8). `RunCost.swift` no longer
  mentions the ceiling at all, and `Refine.metal`'s `flagAround` still marks whole tiles within the
  margin, so a cell just under the ceiling can still refine tiles above it. Whether the estimate
  under-counts needs a Mac run against a district with a ceiling (Beirut's 72 m on 8 m cells).
- **Shear too strong and close-in slabs too stiff** (docs/concrete-strategy.md: OA1 111–137%,
  Chiquito's P7 113–124 mm against 340 mm and never holed, Wang's slabs several times too stiff).
  These are in the detailed shell and hex models in `Structure.metal`, which need GPU runs to
  calibrate; nothing was changed.
- **Earlier unbuilt tests.** `cloud/test-gaps` holds BlastCore (GPU) tests only, with no merge
  base against today's main; they can't run here. `cloud/test-gaps-2` no longer exists.
- **Reflected peaks at a wall** (docs/air-blast-model.md): the cell read is 15–97% of
  Kingery–Bulmash's reflected peak depending on cells per charge length, the unsafe side for
  glass and walls. The documented remedy is refinement at the wall; `--wall-read` stays a
  peaks-only option. No change proposed here.

## What the Studio needs to do

1. Review and merge, or not. With the option off, `make ship` should show bit-identical digests.
2. If the option is to become the default (the user's decision):
   - rerun `scenebench envelope-sdof` on the damage references with the option on, to replace
     the triangle estimate;
   - rerun `blastbench envelope-slabs`, `envelope-walls` and `envelope-regrade`;
   - regenerate `scenebench response-data` and retrain the live response
     (`Scripts/ml/train_response.py`), so the live drag agrees with the full estimate;
   - decide whether levels grade ductility against X_E (UFC) or against the supports' yield, and
     update `EnvelopeDamageTests`' facing-wall expectation to match;
   - land with `make ship ARGS=--full`, the reason in the commit.

## Second round (24 December, after "keep at it")

Three options in all now, every one off by default: no shipped result moves unless one is set.

### Edges held part of the way (`BOMBCAD_EDGE_FIXITY`, 0 to 1)

The largest lead left by the first round: walls that never yield read about half the detailed
rotation, because their junctions are not clamped. With a fixity f, a "fixed" reinforced concrete
panel or strip is elastic on the clamped and simply supported plates' compliances weighed by f and
1 − f, its edges yield at 1/f of the clamped pressure, then it follows the simply supported plate to
the same resistance. f = 1 is supports that yield; f = 0 the simply supported stiffness.

Walls past 0.1° on the damage references (triangular pulses), median share of the detailed rotation:

| Fixity | All 34 | 10 kg | 50 kg | 200 kg | 500 kg |
|---|---|---|---|---|---|
| 1 | 0.60 | 0.51 | 0.74 | 0.50 | 0.66 |
| 0.35 | 0.90 | 0.99 | 0.92 | 0.71 | 0.84 |
| 0 | 1.07 | 1.20 | 1.09 | 0.76 | 0.87 |

About 0.35 brings 10 and 50 kg within 8%. At 200–500 kg no fixity reaches the detailed rotation
(frame action and eroding junctions, as the docs already say). Fitted on one building type and on
the detailed model as referee, so a proposal for a construction setting, not a universal number.
Docs: building-envelopes.md, "Edges held part of the way".

### A sheeted roof that a heavier load keeps on (`BOMBCAD_SHEET_PULLOFF_FROM_SET`)

**A real error, unsafe side.** Sweeping a triangular load from 0.5 kPa to 3 MPa at 2, 10 and 50 ms
over walls and roofs of every construction (one-way and two-way), damage never fell as load rose
except on profiled steel sheeting roofs: blown off its screws from 22.2 kPa at 2 ms, then kept on
(heavy at most) from 34.7 kPa; at 10 ms blown off from 7.3 kPa and kept on from 9.1 kPa.

The pull on the screws counted only deflection past the supports' plane. A sheet that yields
inward keeps a permanent set and pulls on its screws as it springs back towards it, without ever
passing that plane. The fix measures the spring-back from the set, using a new
`SDOFResponse.lowestAfterPeak` (the least deflection after the peak, recorded on every response;
it changes no other result but adds a key where responses are written to JSON, as in the laminated
shell test's report). With it on, the sweep is monotonic. Elastic sheets are judged as before.
Docs: profiled-sheeting.md, "Pull-off after a permanent set". New tests: `SheetPullOffTests` (3).

Because it is an error rather than a modelling choice, I'd recommend turning this one on first; it
was made an option only so that nothing shipped moves without a decision.

### Tests, second round

- BlastModel's whole suite with every option off: 1,120 tests in 228 suites pass (42 min here),
  including the 4 new tests (1 fixity, 3 pull-off).
- With all three options on (fixity 0.35): 1,117 of 1,120 pass. The three that fail each pin
  today's default: `EnvelopeCantileverTests` "A one-way strip resists 8 M / L²…" (its fixed over
  simple stiffness ratio, 5), `EnvelopePanelTests` "A reinforced concrete panel's resistance and
  stiffness, worked by hand" (the clamped stiffness), and `EnvelopeDamageTests`' facing wall
  (moderate to none, as in the first round). No other test moved, the sheet pull-off included.

### Checked and found right

- Kingery–Bulmash (`KingeryBulmash.swift`, Swisdak's fits) against the reference implementation
  from ARBRL-TR-02555's coefficients, Z 0.1 to 40: every parameter within 1% (positive duration
  within 1.0%).
- The envelope panels' plate and yield-line coefficients (Timoshenko's α and β, Johansen's yield
  line, UFC's one-way resistances and stiffnesses, the cracked section, the dynamic increase
  factors).
- Blast injury's dynamic and reflected pressure relations and its duration scaling; the
  air-induced ground shock's attenuation, impedance and superseismic horizontal velocity; the
  fragment penetration's two concrete branches (continuous at x = 2d).
- Not checked against their sources (not reachable from the cloud box): Bowen's and Bass's lethality
  coefficients and UFC's fragment coefficients themselves.

## Third round: the roof fix made the default (24 December, Louis's decision)

In its own commit on top of 089808c6, so that 089808c6 stays the all-options-off comparison with
main. The pull on a sheet's screws is now measured from its permanent set by default;
`BOMBCAD_SHEET_PULLOFF_FROM_PLANE` restores the earlier rule. `BOMBCAD_FIXED_SUPPORTS_YIELD` and
`BOMBCAD_EDGE_FIXITY` stay off. A release-note fragment (`sheet-pull-off.md`, Fixed) is added.

- **Retraining:** yes, for sheeted constructions. The live drag's learned response was trained on
  the earlier rule, so on sheeted buildings it can keep a roof that the full estimate now blows off,
  until `scenebench response-data` is rerun and `Scripts/ml/train_response.py` retrains it. The
  full estimate has the fix at once. No other construction is affected.
- **Needs the Mac:** `blastbench adblast --envelope` (whether the screws still hold on the air's
  strip loads; under the measured pulses they hold on all ten, as `ProfiledSheetTests` checks), and
  any envelope sample with sheeting. A change meant to move results lands with
  `make ship ARGS=--full`, the reason in the commit.
- **Tests on Linux:** the sheet, ADBLAST and new default tests pass; with this rule on, the whole
  suite passed in the all-options run except the three tests that pin the two wall options.

The branch is ready for review.
