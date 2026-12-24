# Cloud report: blast engine review, 24 December 2026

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

The branch is ready for review.
