# Cloud report: missing reference data (31 December 2026)

Branch `claude/project-thread-ar1nnm`, on main at 23db7bd5. Python only; no Swift or Metal was
built or run. Two rounds: the first with only GitHub and PyPI reachable, the second after Louis
allowed www.wbdg.org (and apps.dtic.mil, which still refuses the cloud box).

## Done

- **Two-way panels in the SDOF reference.** `Scripts/reference/plates.py` derives a rectangular
  plate's elastic coefficients (Navier's series simply supported, a Ritz solution clamped),
  Johansen's yield-line resistance and the transformation factors; `sdof.panel` builds a two-way
  panel's SDOF system from them, or (`factors="ufc"`) from UFC 3-340-02's Table 3-13 and
  Figure 3-44.
- **UFC 3-340-02 from WBDG.** The manual with Change 2 (1,943 pages) is vector throughout, so four
  figures were read from their drawing commands into `Fixtures/UFC-3-340-02/` with new scripts in
  `Scripts/digitise-sources/` (the PDF is not committed):
  - **Figure 2-193** (C_r against angle, 20 curves): `oblique.figure_2_193`.
  - **Figure 2-7** (Kingery–Bulmash free-air curves): `kingery_bulmash.ufc_free_air`.
  - **Figure 3-54** (Biggs's elasto-plastic chart, triangular load): checked against `sdof`.
  - **Figure 3-44** (two-way plastic load–mass factor): checked against `plates`.
- **K0 sign.** A second open-source transcription (github.com/jamesenorman2/Blast-Calculator) has
  −2.12492525216, and differs from ours in two far digits elsewhere, so it is not a copy of the
  same port. Supported, not confirmed.

## Tests

All pass: `test-kingery-bulmash.py` (20, 6 new), `test-sdof.py` (12, 1 new), `test-plates.py`
(14, new), `test-compare.py`, `test-blast1d.py`, `test-fixed-supports-yield.py`,
`test-planar-euler.py`. `python3 Scripts/check-doc-links.py` passes. `test-plates.py` is in
`make ci-test`.

## Discrepancies found

- **The free-air stand-in.** The W / 1.8 surface burst reads free-air peak pressure up to 16% low
  close in (0.2–0.5 m/kg^(1/3)) and 7% high at 20 m/kg^(1/3) against UFC's Figure 2-7; impulse and
  duration agree within 2%. Against the chart, the one-dimensional reference's far-field peaks
  agree within 1% from 6 m/kg^(1/3); the 7% shortfall at 20 was the factor's. BombCAD sets a
  surface burst beside a free-air curve through a factor of 2 in its Kinney–Graham comparison, so
  that comparison may carry a similar error; worth checking against the chart.
- **BombCAD's two-way plastic load–mass factors** (`EnvelopePanel.loadMassFactors`): 0.66 simply
  supported and 0.67 clamped, the one-way strip's value. UFC's Figure 3-44 and the yield-line
  mechanism agree on 0.50–0.57 for b/a 1 to 2. The elastic factors (0.68 and 0.64) sit inside
  UFC's Table 3-13 range (0.61–0.79). Effect on peak deflection 0.94–1.10 times where the
  ductility stays below about 20. Changing it moves results, so it is the Studio's decision.
- **UFC's Figure 2-193 in the Mach region** falls much faster than the reference's old linear
  stand-in (at 60° and 300 kPa, 1.65 against 2.82); head-on it is the ideal gas within 1% except
  20–35 kPa (2.5% low).
- **Timoshenko coefficients** in `EnvelopePanel`: within rounding but two simply supported α
  values, a unit or two in the last place. Negligible.

## Not filled, and what would fill them

| Item | Needs | Where |
|---|---|---|
| Kingery–Bulmash free-air fits as fits, and the K0 sign confirmed | ARBRL-TR-02555 (1984) | DTIC answers "The request is blocked" to the cloud box even with apps.dtic.mil allowed; Louis's copy, or a fetch from the Studio |
| Biggs's Table 5.5 itself | Biggs (1964) | Louis's copy (UFC's table and figure now stand in) |
| Brode's chart data | Brode's RAND reports or the *J. Appl. Phys.* papers | rand.org, or Louis's copies |
