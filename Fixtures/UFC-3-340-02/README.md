# UFC 3-340-02's blast charts

Charts from UFC 3-340-02, *Structures to Resist the Effects of Accidental Explosions*, US
Department of Defense, 5 December 2008, digitised by `Scripts/digitise-sources`. The user's copy
is on `$BOMBCAD_DATA/data/UFC-3-340-02/`; only these derived numbers are kept here,
with citation. Units are the manual's own (psi, ms, ft, lb); W is the TNT charge weight in lb.

| File | Figures (PDF pages) | What | How read | Error |
|------|---------------------|------|----------|-------|
| `oblique-reflection.json` | 2-9, 2-10 (161, 162) | Peak reflected pressure (psi) and scaled reflected impulse (psi ms/lb^(1/3)) on a surface against the angle of incidence, 0–85°, for ten scaled normal distances H_c/W^(1/3) of 0.3 to 14.3 ft/lb^(1/3) | Vector: each coloured curve's drawing commands mapped through the chart frame; sampled every 5° | Calibration within 0.14% of the gridlines; the curves as drawn |
| `vented-gas-impulse.json` | 2-153 to 2-163 (304–314) | Scaled gas impulse i_g/W^(1/3) (psi ms/lb^(1/3)) against scaled vent area A/V_f^(2/3), 0.02–5, for W/V_f of 0.002, 0.015, 0.15 and 1.0 lb/ft³, reflected impulses of 20, 100 and 600, and frangible covers W_F/W^(1/3) of 0 to 100 | Vector, each axis fitted to its printed tick labels (pdftotext's positions), each curve named by the number printed at its end | Labels fitted within 0.0003 decades (0.07%) |
| `negative-phase.json` | 2-8, 2-16 (160, 167) | The negative phase of a spherical free-air burst and a hemispherical surface burst against Z = R/W^(1/3) (ft/lb^(1/3)): incident and reflected underpressure (psi), their scaled impulses (psi ms/lb^(1/3)), duration (ms/lb^(1/3)) and wavelength (ft/lb^(1/3)) | Scanned: each line traced column by column at 220 dpi along anchor points read by eye (which only decide which line is meant where lines cross), median-filtered over five columns, sampled every 0.05 in log Z | About ±2 px on 4–5 px lines: ±1–1.5% in value; frames checked against the tick labels |
| `reflected-pressure-coefficient.json` | 2-193 (344 of the Change 2 PDF) | C_r = P_r,α / P_so against the angle of incidence, 0–90° every degree, for 20 incident overpressures of 0.2 to 5,000 psi | Vector, `ufc_2_193.py`: the axes from the frame and gridlines; the four colours used twice followed as two tracks of dashes, tails assigned to the high-pressure bundle | Gridlines within 0.01%; checked by eye against the page |
| `free-air-burst.json` | 2-7 (159 of the Change 2 PDF) | The positive phase of a spherical TNT burst in free air at sea level against Z (ft/lb^(1/3)): P_r and P_so (psi), i_r/W^(1/3) and i_s/W^(1/3) (psi ms/lb^(1/3)), t_a/W^(1/3) and t_o/W^(1/3) (ms/lb^(1/3)), U (ft/ms), L_w/W^(1/3) (ft/lb^(1/3)); every 0.05 in log10 Z | Vector, `ufc_loglog.py`: each axis fitted to the printed tick labels, the legend's samples left out | Tick labels within 0.0006 decades |
| `elastoplastic-triangular.json` | 3-54 (698 of the Change 2 PDF) | Biggs's chart: X_m/X_E of an elasto-plastic one-degree-of-freedom system under a triangular load against T/T_N, for r_u/P of 0.1 to 2.0; every 0.05 in log10 T/T_N | Vector, `ufc_loglog.py` | Tick labels within 0.0003 decades; the SDOF reference reproduces every sample within 0.16% |
| `two-way-plastic-load-mass.json` | 3-44 (669 of the Change 2 PDF) | K_LM in the plastic range for a two-way element on four edges against the yield lines' meeting point x/L, every 0.01 | Vector, `ufc_3_44.py`: linear axes fitted to the tick labels | Tick labels within 0.01% of each axis |

The last four were read in the cloud from the manual with Change 2 as WBDG serves it
(`ufc_3_340_02.pdf`, 1,943 pages, whose page numbers differ from the user's copy's), on 31 December
2026; that PDF itself is not kept here.

Notes. Figures 2-154 and 2-155 print one curve's label as ".03" where the others' sequence has
0.3; it is kept as printed, marked "probably 0.3". Figure 2-16's underpressure close in reads
15.0 psi, against the vacuum's 14.7: the reading error. Figures 2-9 and 2-10 are plots for a
charge at a height H_c above the surface: the manual uses them for the Mach front on the ground
before a structure, but they serve any surface at a known normal distance.
