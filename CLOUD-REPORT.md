# Cloud report: the fast models at 3 and 10 kt

Branch `cloud/large-yield-checks`, from main at 7fdb3d47, worked on the Mac Studio on 2 January
2027. It is not merged: the user has not approved merging this work.

## What was asked

Whether the fast models hold at 3 and 10 kt, and a refit of any that do not. Height of burst and
long-range weather belong to other threads and are not touched.

## What was done

- Reference runs of Beirut's clear-top district at 1.1 kt (the control), 3 kt and 10 kt, full
  and near, and field and arrival exports of four layouts (Beirut and three made-up districts) at
  3 and 10 kt. The runs and judges are on `$BOMBCAD_DATA/large-yields/`.
- The quick estimate, the hybrid far field, the live wave (plain and refined), its arrivals, and
  the live drag's learned response were judged against them. See `docs/large-yield-checks.md`.
- **The live wave was refitted.** Its peak correction gains a factor for the charge's size,
  exp(k0 + k1 k) with k = ln(4 m / W^(1/3)), k0 = −0.6053 and k1 = −0.2134, held between 46 t and
  10 kt (`LiveWave.Coefficients.charge`, `chargeRange`). The learned refinement is still fed the
  wave it was trained on, and where it is taken whole it replaces the factor
  (`LiveWave.Field.chargeCorrection`). `Scripts/fit-live-wave.py --charge` fits it;
  `live-wave-judge --coefficients first` judges the old terms.
- The standing figures `liveWavePeakSight` (0.91 → 0.94), `liveWavePeakShielded` (0.68 → 0.70)
  and `liveWaveLearnedPeakShielded` (0.70 → 0.71) now cite the new section of `docs/live-wave.md`.
  The explorer's words are unchanged by them (9 in 10, 7 in 10).
- A release-note fragment, `docs/release-notes/next/large-yield-checks.md`.

## Results

| Model | 1.1 kt | 3 kt | 10 kt | Verdict |
|---|---|---|---|---|
| Quick estimate, peak / impulse, all strips | 1.03 / 1.05 | 1.06 / 1.11 | 1.10 / 1.21 | Holds on peaks; impulses high, safe side; not refitted |
| Hybrid beyond 1 km, peak | 0.92–1.09 | 0.94–1.07 | 0.90–0.98 | Holds |
| Live wave, peaks within ×1.25 on the 3–10 kt runs, sight / shielded | | 67% / 57% → 81% / 65% | | Refitted |
| Live wave arrivals on Beirut, mean error beyond 200 m | 0.7–2.3% | 2.8–3.1% | 3.9–4.7% | Holds, 2–4% early; factor tried, not kept |
| Learned drag response, walls within 0.1 | 100% (0.5 kt) | 98% | 95% | Holds |
| Learned drag response, roofs within 0.1 | 99% (0.5 kt) | 92% | 71% (CPU preview 79%) | Falls, as the CPU preview does |

On Beirut's 50 held-out runs of 0.06–1.9 kt, the live wave's refit raises peaks within ×1.25
from 91% to 94% in sight and from 68% to 70% behind buildings; refined as the app does, 96% and
70% → 96% and 71%.

## Tests

- `swift test --filter "LiveWave|ErrorBand|Explorer"`: passed, 46 tests in 4 suites (BlastModel) and 18 tests in 5 suites (the app), exit 0.
- New tests: the charge's term (values, monotone, held, the old terms without it), a field scaled
  alike with the times unchanged, old JSON decoding, and the refinement given the trained-on wave
  and replacing the factor where taken whole.
- Four existing tests assumed the live wave without the factor at 1 t and were moved onto the
  trained-on wave (`trainedOn()`), or, in the app's learned-wave test, onto the ratio it now has.
- `xcrun swift-format lint` on the touched Swift files: clean. `python3 Scripts/check-doc-links.py`:
  clean.
- The full `make test` was not run on this branch.

## Discrepancies and open points

- **The quick estimate's impulses drift high with the charge,** ×1.21 at 10 kt. A refit needs
  made-up districts' references at 3–10 kt and would lower loads 5–20%, so it is for the user.
- **New District's hand-over** at 12 m/kg^(1/3) is 2.6 km at 10 kt, beyond Beirut's 2.5 km box,
  so a 10 kt district there has no far field.
- **Glass is saturated** at 3 kt and above in a 2.5 km box and could not be judged.
- **Beirut's peaks at 3 and 10 kt now read ×1.11–1.12 high** on the median with the factor, where
  they read ×0.87–0.95 low before; the made-up districts read ×0.94–1.11.
- **Not done:** widening the explorer's sizes (left as decided on 2 November 2026), and checking
  the cloud model against Minor Scale (LA-11080-MS).
