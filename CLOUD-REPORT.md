# Cloud report: a blast carried far through the weather

Thread "Carry blast far through real weather", 2 January 2027, on main 7c3bb63. Item 1 of the
plan Louis agreed for explosions above a kiloton. Written and tested on the Linux cloud box
(BlastModel only). Nothing in BombCAD's app, BlastCore or Metal was built or run.

## Done

- `Sources/BlastModel/LongRangeBlast.swift`:
  - The still-air blast of a surface burst at any range: Kingery–Bulmash to 40 m/kg^(1/3), then
    a weak shock's decay.
  - The effective sound speed along a bearing, from a lapse rate with a power-law wind or from a
    measured sounding (`CloudSounding`).
  - The wide-angle Crank–Nicolson parabolic equation over rigid ground, frequency by frequency,
    against uniform air.
  - The still wave put through that ratio and read for its peak, positive impulse and arrival.
- `blastmodel long-range` (`Sources/BlastModel/Studies/LongRangeStudy.swift`): headless, one
  bearing, a CSV of the factors, and optionally every received wave (`--waves`).
- `Scripts/reference/long_range.py` and its tests (added to `make ci-test`): still air, an
  exact-arc ray tracer, the closed form in a linear profile, the two-path field, and a plain
  second implementation of the parabolic equation.
- `docs/long-range-blast.md` (method, checks, results table, limitations, sources), with a line in
  `docs/large-scenes.md`.
- No release-note fragment, because nothing the app shows has changed. Add one when it is wired
  to the app.

## Test results

- `swift test --filter LongRangeBlastTests` (Linux, debug): 6 of 6 pass in 55 s.
- `python3 Scripts/reference/test-long-range.py`: 6 of 6 pass.
- `python3 Scripts/check-doc-links.py`: passes.
- `swift format lint --strict` on the changed Swift files: clean.
- Not run: `make build-strict` and `make check-affected` (they need the Mac).

## Findings

- At 20 km from 1 kt the peak ranges from 0.25 (upwind, 5 m/s) to 1.9 (downwind) of the still
  air's. A morning sounding at Las Vegas gives 2.1 eastward and 0.54 westward. The standard lapse
  alone gives 0.44. The largest gains, 2 to 2.5, come from surface inversions and winds that grow
  with height. The table is in the doc.
- Impulse gains less than the peak, and often falls, because refraction splits the wave into
  separate arrivals.
- Against Reed's review (OSTI, read after Louis allowed the host): his focus factors are typically
  2 and at most 3 under a surface inversion, and 1.6 and at most 4 under a jet stream. The
  gains here, 1.6 to 2.4, fit that range. He also reports that calibration shots fired minutes
  apart vary by a factor of 1.6.
- No open sounding exists for Beirut on 4 August 2020: its IGRA record ends in 2007, and
  Wyoming has none for Beirut or Bet Dagan that day. The nearest are Cyprus's, or ERA5, which
  needs an account.
- Beyond 40 m/kg^(1/3) the weak-shock law falls as R^−1.24 at 1 kt, against Reed's R^−1.2 for
  measured long-range blasts (taken from a search summary only).

## Discrepancies and open points

- **ANSI/ASA S2.20 not used.** It is paywalled, and it is the standard for both the long-range
  decay and refraction. If Louis has a copy, it is the first check.
- **Not validated against any measured record**, only against Reed's summary focus factors.
  DTIC still blocks downloads, so the large ANFO shots' microbarograph records are out of reach.
- **Kingery–Bulmash may double-count weather** at its far end, because its field data were taken
  in real air.
- **Wide-angle limit.** Rays steeper than about 30° arrive late, by 0.16 s at 20 km with an
  extreme gradient of 20 m/s a km. Realistic profiles stay well inside the limit.
- **No turbulence**, so upwind shadows are too deep. No terrain, and no air burst yet (that is a
  separate thread).

## For the Studio

Run `make ship` to check the build on the Mac. No defaults changed, and no solver or shader code
was touched.
