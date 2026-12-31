# Cloud report: missing reference data (31 December 2026)

Branch `claude/project-thread-ar1nnm`, on main at 23db7bd5. Python only; no Swift or Metal was
built or run.

## Done

- **Two-way panels in the SDOF reference.** New `Scripts/reference/plates.py` derives a
  rectangular plate's elastic coefficients (Navier's series simply supported, a Ritz solution
  clamped), Johansen's yield-line resistance (by a search, checked against the closed form) and
  Biggs's transformation factors from the elastic and mechanism shapes. `sdof.panel` builds a
  two-way panel's SDOF system from them, simply supported or clamped, with Biggs's bilinear
  backbone for clamped edges. Documented in `docs/reference-calculations.md#two-way-panels`.
- **K0 sign.** A second open-source transcription of the SaferGuard coefficients
  (github.com/jamesenorman2/Blast-Calculator) carries −2.12492525216 for the positive duration's
  middle piece. It differs from ours in two far digits elsewhere, so it was not copied from the
  same port. That supports the sign; the report itself is still unread.

## Tests

`python3 Scripts/reference/test-plates.py` (new, 12 tests), `test-sdof.py` (11),
`test-kingery-bulmash.py`, `test-fixed-supports-yield.py` and `test-compare.py` all pass.
`python3 Scripts/check-doc-links.py` passes. `test-plates.py` is added to `make ci-test`.

## Discrepancies found

- **BombCAD's two-way load–mass factors** (`EnvelopePanel.loadMassFactors`): 0.68 elastic and
  0.66 plastic simply supported, 0.64 and 0.67 clamped. Derived: elastic 0.63–0.64 simply
  supported and 0.59–0.62 clamped, plastic 0.50–0.57 for b/a 1 to 2. The plastic values look like
  the one-way strip's 0.67, which a two-way mechanism reaches only as b/a grows without bound. The
  effect on peak deflection is 0.94–1.10 times where ductility stays below about 20. Biggs's Table
  5.5 was not to hand to settle the elastic values, which may rest on an approximate shape.
- **Timoshenko coefficients** in `EnvelopePanel`: all within rounding but the simply supported α at
  b/a 1.1 (0.00485 against 0.004869) and 1.4 (0.00705 against 0.007085), a unit or two in the last
  place. Negligible.

## Not filled, and what would fill them

The cloud box reaches only GitHub and the Python package index. DTIC, WBDG, RAND, the UN and the
Internet Archive were all refused, and a search found no open copy of these on GitHub.

| Item | Needs | Where |
|---|---|---|
| Kingery–Bulmash spherical free-air fits | ARBRL-TR-02555 (1984) | DTIC (apps.dtic.mil) |
| K0 sign, confirmed | ARBRL-TR-02555 | DTIC |
| UFC Fig. 2-193 (C_r against angle) | UFC 3-340-02 (public domain) | WBDG (www.wbdg.org) |
| Biggs's response charts | UFC 3-340-02 Chapter 3's charts of the same response serve, being public; Biggs's book is copyright, so readings only | WBDG, or Louis's copy of Biggs |
| Biggs Table 5.5 | Biggs (1964) or a source reprinting it | Louis's copy |
| Brode's chart data | Brode's RAND reports on spherical blast waves, or the 1955/1959 *J. Appl. Phys.* papers | rand.org, or Louis's copies |
