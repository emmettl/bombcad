# Studio check, round 2: the December improvements after 0.10.0

Branch `cloud/studio-check-2`, built and run on the Mac Studio (M4 Max, 36 GB, macOS 27.3.1) on
25 December 2026. It is `cloud/integration-after-0.10.0` with `cloud/outcome-spread-120` (up to
ef2ab3ca, the shared load error on at 0.06), `cloud/live-response-agreement` and `cloud/sdof-gpu`
merged in, then rebased onto main at 445fe2d1 (0.10.0) as plain commits. Its tree is that of a
straight merge of main into the merged branch, apart from this report.

## What was done

- **Build.** Strict build with Metal passes. One fix: `spreadOutcomes` is `nonisolated`, as the
  detached full estimate reads it off the main actor (f48df845's counterpart).
- **The merges.** One conflict in code: `EnvelopeWallProbability` took both the kept draws
  (outcome spread) and the batch of SDOF responses (`SDOFBatch.judged`).
- **"Show other ways it could go".** Exercised offscreen on the explorer's square by a new
  interface-review capture (`InterfaceReviewExplorerTests.spread`). The five outcomes run milder
  to worse: glass reaches 180, 210, 220, 220 and 250 m; walls are damaged on 70, 80, 90, 98 and
  113 buildings.
- **The live drag retrained for the sheet pull-off.** The 63 pieces of pack-e were made again on
  the new rule; their inputs are identical row for row and 1,689 of 16,576,406 labels moved. The
  component network was retrained (seed 1, 40 epochs, Studio GPU), the glass and walls networks
  kept byte for byte. `LiveResponseAgreementTests` passes: sheeted roofs 99.7% exact with the
  network lower on 1 of 600 rows, from 97.7% and 13; every group 99.0–99.8%. Details in
  [learned models](docs/learned-models.md#retrained-for-the-sheet-pull-off-25-december-2026).
- **`blastbench adblast --envelope`** reads as in
  [profiled sheeting](docs/profiled-sheeting.md#against-adblasts-cladding-as-an-envelope); it
  does not use the networks.
- **`BOMBCAD_SDOF_GPU` timed** on Beirut's near box: the judgement took 8.4 and 6.3 s on the CPU
  and 11.1 and 10.9 s with the GPU's batch (load 10–18), with every building's result the same.
  Recorded in [performance](docs/performance.md). It stays off.

## The cell-size cap (the user's decision; nothing changed)

The held cells are W^(1/3) × 0.15: **0.55 m at 50 kg, 1.19 m at 500 kg and 2.56 m at 5 t**. The
report on `cloud/live-response-agreement` gave 5.5 m and 11.9 m, a factor of ten too large.

On the explorer's square and street at 300 m, the surrogate's façade peak over the solver's, on
the explorer's 2 m cells:

| Charge | Square, term carried on | Square, capped | Street, carried on | Street, capped |
|---|---|---|---|---|
| 50 kg | 0.80 | 1.36 | 0.64 | 1.08 |
| 500 kg | 1.12 | 1.39 | 0.65 | 0.81 |
| 5 t (inside the range) | 1.20 | 1.20 | 0.76 | 0.76 |

On uniform 1 m cells the runs' peaks rise 7–21%, so 2 m is not converged. Refining the air by 2
or 4 does not move the recorded façade loads (within 0.03), since they are recorded on the base
cells. The converged comparison is in [below](#convergence).

## Convergence

0.5 m cells over the whole 300 m box would be 345 million cells, past the Studio's memory, so the
three charges were run again on 2, 1 and 0.5 m uniform cells on a box of radius 150 m (86 million
cells at 0.5 m, about 4 minutes each). The strips are those within 150 m, so the numbers differ
from the 300 m table above. Halving the cells raises the runs' peaks by 3–21% from 2 to 1 m and
by 1–8% from 1 to 0.5 m, so 0.5 m is within a few per cent of converged.

The surrogate's peak over the 0.5 m run's:

| Charge | Square, carried on (2 m) | Square, capped | Street, carried on (2 m) | Street, capped |
|---|---|---|---|---|
| 50 kg | 0.62 | 1.05 | 0.83 | 1.41 |
| 500 kg | 0.83 | 1.04 | 0.92 | 1.14 |
| 5 t (control) | 0.98 | 0.98 | 0.87 | 0.87 |

The cap is right on the square and 14–41% high on the street; the term carried on is 17–38% low
on the square and 8–17% low on the street. Neither fits both scenes. Holding the term halfway (the
geometric mean of the two factors) gives 0.81, 0.93, 1.08 and 1.03. Limitations: two scenes, the
near 150 m only, one charge position, and peaks only (the impulse moves 0.93–1.04).

## Test results

`make ship ARGS=--full` (format, lint, build-strict with no warnings, the full check). The first
full check passed BlastCore (683 tests) and BlastModel (1,137) and failed 4 of 508 app tests, all
in `AccessibilityLabelTests`: it listed `Sources/BombCAD` by `URL.path()`, which percent-encodes,
so the folder was not found in a checkout whose path has a space. Fixed to the plain path; the
suite passes (11 tests), and the full check was run again before the merge.

## Not done

- `BombCAD live-bench` and the app's radiant heat with `BOMBCAD_APP_FIREBALL_GPU` were not timed
  in the app window; control of the app was not granted.
