# Cloud report: two-way panels' plastic load–mass factor (31 December 2026)

Branch `cloud/two-way-load-mass`, on main at 923f36e (0.11.0). Louis said yes on 31 December to
correcting the factors after 0.11.0. Changes results: land with `make ship ARGS=--full`. Swift
built and tested on Linux (BlastModel only); nothing Metal was built.

## Done

- `EnvelopePanel.loadMassFactors(_:a:b:)`: the plastic factor is now the yield-line mechanism's,
  `mechanismLoadMass`, K_LM = 2 (b − c) / (3b − 2c) with c Johansen's ridge end: 0.50 for a square
  panel, 0.522 at b/a 1.2, 0.547 at 1.5, 0.574 at 2, matching UFC 3-340-02 Figure 3-44 within
  0.002 (digitised on `claude/project-thread-ar1nnm`). It was 0.66 simply supported and 0.67
  clamped for every panel, the one-way value. Reinforced concrete, reinforced blockwork and
  unreinforced masonry two-way panels take it; glass uses only its elastic factor; an arching wall
  keeps the strip's 0.66, its mechanism being one-way. Elastic factors are unchanged (0.68 and
  0.64, inside UFC Table 3-13's 0.61–0.79).
- A test against Figure 3-44's values, the docs (`building-envelopes.md`) and a release-note
  fragment.

## Tests

`swift test` on Linux: 1,141 BlastModel tests pass, LiveResponseAgreementTests among them.

## What moves

The 6,900 cases LiveResponseAgreementTests judges (each wall and roof of its test row, five
constructions, 50 to 5,000 kg, loads moved up to 0.8 of a decade), CPU levels before and after:
18 change (0.26%). 13 concrete and blockwork panels by one level at one end of their range
(10 lower, 3 higher); 5 unreinforced masonry walls from heavy to failed. Sheeting and CLT do not
change. The live drag's network still agrees within its pinned shares, so no retraining is needed
by that test; a retrain would recover the few rows it now misses. Not rerun: the Mac's
`blastbench` digests and app scenes.

## Kinney–Graham comparison (report only, nothing changed)

`blastbench validate` compares a 100 kg charge centred at ground level on BombCAD's rigid ground
with Kinney–Graham free air for 200 kg. For a charge centred on a perfectly rigid plane the
image makes that exact, so this is not the reference's error (the W / 1.8 step there turned
Kingery–Bulmash's real-ground surface curves into free air). Against Kingery–Bulmash's free-air
curves as UFC's Figure 2-7 draws them, Kinney–Graham itself, at the five gauges (5–25 m, Z 0.85–4.3
m/kg^(1/3) for 200 kg): peak 1.07, 1.09, 1.04, 0.99, 0.96; impulse 0.64, 0.90, 0.98, 0.98, 0.97.
So the comparison is sound in its conversion, but Kinney–Graham is 4–9% above Kingery–Bulmash in
peak at 5–15 m and 36% below it in impulse at 5 m. Adding the Figure 2-7 curve beside it would
show both.
