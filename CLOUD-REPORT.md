# Cloud report: the live response checked against the CPU rules it copies, and loads outside the fitted cells marked

Branch `cloud/live-response-agreement`, on main at 540ce86b. Thread "Find better uses for learned
models", 25 December 2026. Built and tested on Linux only (Swift 6.4, BlastModel); no Metal, no app.

## What's done

- **`Tests/BlastModelTests/LiveResponseAgreementTests.swift`** (new, one test). It judges the live
  drag's component network against `EnvelopeDamageAssessment.assess` component by component. The
  scene is `FacadeGlassProbabilityTests.row()` on 2 m cells, built five ways that between them take
  every wall kind and every roof kind (the sheeted roof twice). Each wall, façade strip and roof is
  judged at 50 kg, 500 kg and 5 t, under its own predicted load and under loads moved by
  −0.8 to +0.8 of a decade in peak and impulse, as `ResponseData.swift` makes its extra rows. It
  fails a group (one kind of wall or roof) whose level agrees exactly on under 98% of rows, within
  one level on under 99%, or with the network's level below the CPU's on over 1%. It adds a check
  and changes no result.
- **`docs/learned-models.md`**: a short section, "The networks against the CPU rules they copy".

## Test results

| Tree | Result | Sheeted roofs: exact / within one / network lower |
| --- | --- | --- |
| This branch (main 540ce86b) | passes, 34 s | 99.3% / 99.8% / 2 of 600 |
| cloud/blast-engine-review 37ad473b (pull-off from the set, default) | fails on sheeted roofs only | 97.7% / 98.8% / 13 of 600 |
| The same with `BOMBCAD_SHEET_PULLOFF_FROM_PLANE=1` | passes | as main |

On main every group gives 98.9–100% exact, 99.3–100% within one, and the network lower on at most
0.34% (4 of 1,200 rows). The blast-engine branch was tested in a scratch worktree with this test
file copied in; nothing was committed there. `python3 Scripts/check-doc-links.py` passes, and
`swift format lint --strict` passes on the new file.

## Discrepancies found

- **The live drag disagrees with the roof fix, as expected.** With 37ad473b, the network keeps
  sheeted roofs at a lower level than the CPU on 13 of 600 rows (2 on main): the unsafe side. When
  37ad473b lands, this test fails until `scenebench response-data` is rerun and
  `Scripts/ml/train_response.py` retrains the networks. Merging the test first makes that visible.
- **The pull-off fix changes nothing at the loads a whole look gives this row.** A look at 10 kg to
  30 t, the row all sheeted, gave the same roof chances and damage colours on both trees. Only the
  load sweep exposes it, which is why the test sweeps.

## Limits

- The component network's levels only; the glass and walls networks' chances are not compared.
- One small scene; a rule change that moves only rare loads could pass. The thresholds sit about
  1% under today's shares, so a retrain that agrees less well would also fail and need new numbers.

## Second commit: loads outside the fitted cells marked (nothing moved)

On the coordinator's go (25 December 2026, not the user's approval), in its own commit, b5b8f06e,
so it can be dropped alone.

- `FacadeLoadSurrogate.fittedCellRange` = 0.018–0.15 m/kg^(1/3): every fit taken together (the
  first fit's 4 m runs 0.05–0.15, their 2 m rerun 0.025–0.074, Beirut's five near boxes on 2 m at
  150–1,300 t 0.018–0.038). The widest reading, so only loads no fit has seen are marked.
- `Prediction.outsideCells` marks a load whose charge's cells over W^(1/3) lie outside it;
  `Estimate.outsideCells` counts them. The app's quick-estimate status
  (`SimulationModel+ChargeDrag.swift`) and the headless quick estimate's text (`HeadlessRun.swift`)
  say how many. The headless JSON is unchanged (no new key).
- Marked: the explorer's 50 and 500 kg on 2 m, 50 kg to 5 t on Beirut's 6 m, and 500 t on 1 m.
  Not marked: 5 t on 2 m, 500 t on 2 m (0.025, inside the 2 m refit), 20–500 t on 4 m.
- No value changes. A new `SurrogateGapTests` case pins the open face's Z 10 peak share at the
  values measured before the change, for eight charge and cell pairs.
- The live preview's look (`livePreview`) gives no per-component predictions, as with the
  distance flag, so the count shows on the full estimate, not while dragging.
- Docs: `surrogate-first-look.md` limitations; fragment `docs/release-notes/next/estimate-cells-outside-fit.md` (limitation).
- Tests on Linux: `SurrogateGapTests` (13) and the surrogate, live-response, explorer, hybrid,
  glass, charge-inference, learned-field and protection suites: 153 tests in 25 suites pass. The two
  BombCAD app lines are unbuilt (no AppKit here); `swift format lint --strict` passes on every
  touched file.

## The runs that would settle the cap (for the Studio)

The question: at the explorer's small charges, do the solver's loads follow the cell term as it is
carried on (low peaks), or the term held at its range (×1.24–2.67 higher)? And how far are the
explorer's own 2 m runs from converged ones?

**Geometry.** The explorer's square and street, as `drag-time` judged them: `--osm
$BOMBCAD_DATA/explorer/<scene>/district.osm --centre 0,0 --radius 300`, rigid ground, the charge at
the scene's middle. **Charges:** 50 kg, 500 kg and 5 t (5 t is inside the range: the control).
**Cells:** 2 m (the explorer's), and 2 m refined by 2 and by 4 (1 m and 0.5 m where the shock is).
18 runs. Each lasts to the arrival at 300 m plus the positive phase (`--until 1.2` covers 50 kg;
0.8 s is enough at 5 t). These are small runs (about 2.7 million base cells); at the Beirut near
box's rate (35 million cells, 3 s, 42 s) each should take minutes, the whole set well under an hour
of GPU, under gpu-slot.

```bash
export BOMBCAD_DATA=/Volumes/StudioData/bombcad
for scene in square street; do
  for mass in 50 500 5000; do
    for level in 0 1 2; do   # 2 m, 1 m, 0.5 m
      out=$BOMBCAD_DATA/cap-runs/$scene-$mass-L$level
      refine=$([ $level = 0 ] && echo "" || echo "--refine 2 --levels $level")
      ~/.local/bin/gpu-slot --mem 8 scenebench district-compare \
        --osm $BOMBCAD_DATA/explorer/$scene/district.osm --centre 0,0 --radius 300 --dx 2 \
        --mass $mass --ground rigid --until 1.2 $refine --save-loads $out/loads --out $out
      scenebench surrogate-judge --osm $BOMBCAD_DATA/explorer/$scene/district.osm --centre 0,0 \
        --radius 300 --dx 2 --mass $mass --loads $out/loads --surrogate-dx 2 --out $out/judged.json
    done
  done
done
```

Check each flag against the commands' own usage first (`district-compare` takes `--refine`,
`--levels`, `--save-loads`; `surrogate-judge` takes `--surrogate-dx`; `--ground rigid` is assumed,
as the explorer's ground is rigid). Then, for the cap's other option, judge the same strips with
the term held: `--surrogate-dx` set to the held cells (W^(1/3) × 0.15: 5.5 m at 50 kg, 11.9 m at
500 kg).

**How to read it.** By scaled distance, as `surrogate-judge` prints, the surrogate's peak over the
run's:
- if the surrogate at 2 m matches the 2 m runs (about 1.0) and the refined runs read higher, the
  term is right about the runs and the explorer is showing an under-resolved 2 m answer: the fix is
  finer cells or a converged-load correction, not the cap;
- if the 2 m runs read near the held term, the cap is right;
- the 5 t runs, inside the range, should match either way: if they don't, something else is off.
Then the glass and walls at those loads, through `surrogate-judge`'s own SDOF, say whether it
changes what a user sees.

## The cell-size term (no change made)

The coordinator asked for evidence on capping the façade surrogate's cell term at its fitted range
(cell / W^(1/3) of 0.05–0.15 m/kg^(1/3)). For a face in the open, squarely facing the charge,
Z 5–20, capping would multiply the peak by:

| Cells | 50 kg | 500 kg | 5 t | 500 t |
| --- | --- | --- | --- | --- |
| 2 m (explorer square, street) | ×1.70 | ×1.24 | ×1.00 | ×0.75 |
| 6 m (explorer Beirut) | ×2.67 | ×1.95 | ×1.42 | ×1.00 |

These factors hold the term at 0.05–0.15, the range the docs gave. With the range as marked now
(0.018–0.15, the 2 m refit included), 500 t on 2 m is inside and would not move; the small charges'
factors are as shown. The impulse moves 0.91–1.03 times. With the cap, the open face takes 0.45–0.52 of Kingery–Bulmash's
reflected peak at every capped step, as in the fit's own regime. The effect on glass and walls was not
measured. Capping also changes the inputs the live networks are fed, so their agreement with the full
estimate would need re-judging.

The branch is ready for review.
