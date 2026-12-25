# Cloud report: the live response checked against the CPU rules it copies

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

## The cell-size term (no change made)

The coordinator asked for evidence on capping the façade surrogate's cell term at its fitted range
(cell / W^(1/3) of 0.05–0.15 m/kg^(1/3)). For a face in the open, squarely facing the charge,
Z 5–20, capping would multiply the peak by:

| Cells | 50 kg | 500 kg | 5 t | 500 t |
| --- | --- | --- | --- | --- |
| 2 m (explorer square, street) | ×1.70 | ×1.24 | ×1.00 | ×0.75 |
| 6 m (explorer Beirut) | ×2.67 | ×1.95 | ×1.42 | ×1.00 |

The impulse moves 0.91–1.03 times. With the cap, the open face takes 0.45–0.52 of Kingery–Bulmash's
reflected peak at every capped step, as in the fit's own regime. The effect on glass and walls was not
measured. Capping also changes the inputs the live networks are fed, so their agreement with the full
estimate would need re-judging.

The branch is ready for review.
