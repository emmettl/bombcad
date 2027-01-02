# The fast models at 3 and 10 kt

The charge slider goes to 10 kt of TNT, but the fast models that answer in seconds were fitted
and judged on BombCAD's own runs of 0.05–2 kt. This page checks them at 3 and 10 kt against full
runs of the same scenes, on 2 January 2027, and records the one refit it led to. The models are the
[quick estimate](surrogate-first-look.md) (the façade load surrogate), the [hybrid far
field](hybrid-far-field.md), the [live blast wave](live-wave.md) and its learned refinement, and
the [live drag's learned response](learned-models.md#the-live-drags-learned-response-1-november-2026).

The runs, judges and scripts are on `$BOMBCAD_DATA/large-yields/`. Every comparison is with
BombCAD's own runs, not with measurement: no blast record above a kiloton was used.

## What holds and what does not

- **Holds: the quick estimate's peaks.** On Beirut's buildings the façade peaks are 1.06 and 1.10
  of a full run's on the median at 3 and 10 kt, against 1.03 at 1.1 kt on the same build and
  reference. **Does not quite: its impulses.** They drift high with the charge, 1.05 at 1.1 kt,
  1.11 at 3 kt and 1.21 at 10 kt. High is the safe side, and no refit was made
  ([below](#the-quick-estimate)).
- **Holds: the hybrid far field's peaks** beyond a 1 km hand-over, 0.94–1.07 of the full run's at
  3 kt and 0.90–0.98 at 10 kt. Its impulses read up to 1.24 and 1.27 times the run's there. At 10 kt New District hands
  over at 2.6 km, beyond Beirut's 2.5 km box, so it runs the whole district in the air
  ([below](#the-hybrid-far-field)).
- **Did not hold, and refitted: the live wave's peaks.** On the median of each run it read them
  ×0.73–0.95 of the runs' at 3–10 kt, low. Its correction had no term
  for the charge's size, and its own training data already showed the trend. A factor for the
  charge's size, fitted on the made-up districts, raises a 10 kt wave's peaks ×1.28. It takes
  Beirut's 50 held-out runs of 0.06–1.9 kt from 91% to 94% of cells in sight within ×1.25, and
  from 68% to 70% behind buildings ([below](#the-live-wave)).
- **Holds, a little worse: the live wave's arrivals.** Beyond 200 m they come 2–4% early at
  3–10 kt, with a mean error of 2.8–4.7% against 0.7–2.3% at 0.06–1 kt. A term for them was fitted and not kept: on
  Beirut it made them as late as they had been early.
- **Holds: the live drag's learned response,** mostly. At 3 kt it agrees with the full estimate
  on the walls of 98% of buildings and the damage colour of 98%. At 10 kt the walls fall to 95%
  and the roofs to 71%. The CPU's own preview falls as far, to 92% and 79%, so most of it is the
  preview's one-roof-per-building approximation, not the networks
  ([below](#the-live-drags-learned-response)).
- **Cannot be judged here: the glass.** At 3 kt and above every building side in Beirut's 2.5 km
  box has glass broken and blown out in the runs and in every model, so the glass says nothing at
  these yields on this scene.

## The references

Beirut's district as the clear-top references of 25 October 2026 were run ([the hybrid far
field](hybrid-far-field.md#judged-again-against-a-clear-top-reference-25-october-2026)): 8 m cells
refined once to 4 m under New District's ceiling, footprints on 4 m cells, the ground a staircase,
a 5 km box with a 640 m top, the charge at the port. The full runs went to 11 s at 3 kt and 12 s
at 10 kt, so that the far strips' positive phase ends inside the run. Runs to 8 s gave the same
judgements to within 0.03. A 1.1 kt run on the same build is the control. The near runs reach
1,324 m and 3.5 s, as before. On the Studio, shared with other work, the full runs took 349 s and
506 s.

For the live wave, `scenebench field-export` ran four layouts of the learned field's dataset at 3
and 10 kt on 4 m cells, 2,560 m square, with the top 4 m/kg^(1/3) over the charge (588–924 m):
Beirut with the charge at the port, and three made-up districts (perimeter blocks, towers, and the
mixed blocks). Each was run again with `--arrival`.

Three things change with the charge's size in these runs, and the fast models see each of them
only through their fitted terms:

1. **The cells resolve a large charge better.** A 4 m cell is 0.039 m/kg^(1/3) at 1.1 kt and
   0.019 at 10 kt, so a 4 m run's shock is sharper and its peaks higher, relative to
   Kingery–Bulmash's, the larger the charge.
2. **The buildings shrink against the wave.** The same street is half as long in scaled terms at
   10 kt as at 1.2 kt, so it shields less.
3. **The positive phase lengthens** as the cube root of the charge, so the same walls are loaded
   more nearly statically.

## The quick estimate

`scenebench surrogate-judge` with the adopted terms, the surrogate asked for 4 m cells' loads.
Strips' peak and impulse over the run's (median), and, of the components either calls damaged,
the share given the run's level:

| | 1.1 kt | 3 kt | 10 kt |
|---|---|---|---|
| All strips, peak / impulse | 1.03 / 1.05 | 1.06 / 1.11 | 1.10 / 1.21 |
| In sight, peak | 1.31 | 1.47 | 1.65 |
| Z 5–7 m/kg^(1/3), peak / impulse | 0.99 / 0.89 | 1.06 / 0.94 | 1.08 / 1.05 |
| Z 7–10, peak / impulse | 1.02 / 0.97 | 1.05 / 1.05 | 1.13 / 1.24 |
| Z 10–14, peak / impulse | 1.05 / 1.04 | 1.11 / 1.15 | 1.05 / 1.25 |
| Concrete, exact (the run's own triangle) | 0.29 (0.68) | 0.22 (0.69) | 0.38 (0.77) |
| Roofs, exact (the run's own triangle) | 0.39 (0.52) | 0.46 (0.63) | 0.53 (0.70) |

- **The impulse drifts high with the charge, and in sight the peak too.** The surrogate's cell
  term (the logarithm of the cell over W^(1/3)) was fitted over 0.018–0.15, and 4 m at 10 kt sits
  at its fine end. Its fitted slope does not carry the runs' change over that range in full.
- **The walls and roofs are judged no worse.** The share given the run's level is 0.22–0.53,
  within the range it had at 0.2–1.1 kt (29–51% of concrete, 29–64% of roofs), and as before the
  run's own loads, as triangles, reach only 0.68–0.77 themselves. Run the scene for the structure.
- **No refit was made.** A refit wants made-up districts' runs at 3–10 kt with their envelope
  histories, to keep Beirut held out. On these figures it would lower the quick estimate's loads
  at 3–10 kt by about 5–20%, the unsafe direction, so it is left as a decision
  ([future work](#future-work)).

## The hybrid far field

`scenebench hybrid-judge`, a 1 km hand-over and the match carried flat, as New District's sets.
The near run is matched at 800–1,000 m, then the surrogate carries the rest. The hybrid's peak and
impulse over the full run's, median:

| Distance | 1.1 kt | 3 kt | 10 kt |
|---|---|---|---|
| Match at the hand-over, peak / impulse | ×0.97 / ×1.03 | ×0.94 / ×1.06 | ×0.85 / ×0.99 |
| 1–1.25 km | 1.03 / 1.05 | 1.00 / 1.10 | 0.95 / 0.99 |
| 1.25–1.5 km | 1.02 / 1.08 | 0.99 / 1.15 | 0.90 / 1.06 |
| 1.5–1.75 km | 1.06 / 1.11 | 1.03 / 1.21 | 0.94 / 1.19 |
| 1.75–2 km | 1.09 / 1.14 | 1.07 / 1.24 | 0.98 / 1.27 |
| 2–2.5 km | 0.97 / 1.08 | 0.97 / 1.19 | 0.91 / 1.23 |
| 2.5–3 km | 0.92 / 1.06 | 0.94 / 1.19 | 0.90 / 1.27 |

- The match takes back the surrogate's high peaks (×0.85 at 10 kt), so the far peaks hold. The
  impulses are matched at the hand-over but rise beyond it, as the surrogate's do.
- New District hands over at 12 m/kg^(1/3): 1.7 km at 3 kt and 2.6 km at 10 kt. At 10 kt on
  Beirut's 2.5 km there is no far field, and the whole district runs in the air.

## The live wave

`scenebench live-wave-judge`, the wave alone (`--blend 0,1`), each cell 2 m over the ground.

**What was wrong.** The correction to Kingery–Bulmash was fitted on 4 m runs of 0.05–2 kt, where
a 4 m cell is coarse against the smallest charges and their runs' peaks come out low. With no
term for the charge's size, the fit averaged that away. The wave's peak over the run's, on the
median of each run, was already ×1.11 below 100 t and ×0.92 at 1.2–2.2 kt on the made-up districts
it was fitted on, and ×0.88 at 3 kt and ×0.73 at 10 kt on the new made-up runs. On Beirut, held
out, it was ×1.15 below 100 t, ×0.93 at 1.2–2.2 kt, and ×0.95 and ×0.87 at 3 and 10 kt.

**The charge's term.** `Scripts/fit-live-wave.py --charge` keeps the terms of 1 November 2026 and
fits k0 + k1 k on what they leave, where k = ln(4 m / W^(1/3)) is the 4 m runs' cell over the
charge's length. On the 150 made-up runs and the six new made-up ones, Beirut held out, it gave
k0 = −0.6053 and k1 = −0.2134, over k from −3.99 (10 kt) to −2.22 (46 t), held beyond. The wave's
peak is raised ×1.28 at 10 kt, ×1.17 at 3 kt and ×1.09 at 1 kt, and lowered ×0.88 at 46 t. The
cells' log scatter falls from 0.265 to 0.251. Fitted on the 150 runs alone, k1 is −0.2120, the same
to 0.002.

**Judged.** The share of cells within ×1.25 of the run, and the median, the terms of 1 November
to the left of each arrow:

| Runs | In sight | Behind buildings |
|---|---|---|
| Beirut's 50 runs, 0.06–1.9 kt (held out) | 91%, ×1.02 → 94%, ×1.04 | 68%, ×1.02 → 70%, ×1.05 |
| Beirut's 1,000–1,500 m band | 100%, ×1.01 → 99%, ×1.07 | 75%, ×0.96 → 77%, ×1.00 |
| Beirut's 1,500–2,000 m band | 100%, ×0.97 → 100%, ×1.06 | 68%, ×0.88 → 80%, ×0.95 |
| The eight new runs, 3 and 10 kt | 67%, ×0.92 → 81%, ×1.13 | 57%, ×0.85 → 65%, ×1.05 |
| The same, refined as the app does (700 → 1,200 m) | 87%, ×0.95 → 84%, ×1.01 | 63%, ×0.89 → 71%, ×0.99 |
| Beirut's 50 runs, refined as the app does | 96%, ×0.97 → 96%, ×0.97 | 70%, ×1.00 → 71%, ×1.02 |

Run by run on the new runs, the wave alone, the median went from ×0.73–0.95 to ×0.94–1.12:
Beirut's two ×1.11–1.12, the perimeter blocks ×0.94–0.95, the mixed blocks ×0.99–1.00 and the
towers ×1.11. So at these yields the wave is about right on the made-up districts and a little
high on Beirut, where it had been low on both. Three of the new runs' six made-up ones are in the
term's fit, so the new runs are not wholly held out; Beirut's are.

**The learned refinement** was trained on the wave of 1 November, so it is still given that wave
and its corrections are over it. Where it is taken whole, within 700 m, it replaces the charge's
term; from 1,200 m out the term stands alone; between, each by its share
(`LiveWave.Field.chargeCorrection`). Within 700 m the refined wave is what it was.

**Arrivals.** On Beirut at the port, the wave's arrivals beyond 200 m came ×0.97–0.98 of the run's
at 3 kt and ×0.96 at 10 kt, with a mean error of 2.8–3.1% and 3.9–4.7% (in sight and behind
buildings), against 0.7% and 2.3% on Beirut's eight runs of 0.06–1 kt. A charge's term fitted on
the made-up runs' arrivals the same way gave ×1.03–1.04 on Beirut, as late as they had been early,
with no smaller error. It was not kept.

## The live drag's learned response

`scenebench drag-time --agreement`, Beirut's 4 m layout, the full estimate on 100 draws with the
yield within ×1.5. The share within 0.1 of the full estimate, learned response / the CPU's
preview on 20 draws:

| | 0.5 kt | 3 kt | 10 kt |
|---|---|---|---|
| Glass blown out | 98.6 / 93.2% | 99.1 / 92.2% | 100.0 / 100.0% |
| Walls moderate or worse | 100.0 / 99.9% | 98.2 / 96.8% | 94.8 / 92.0% |
| Walls heavy or worse | 100.0 / 100.0% | 98.7 / 97.9% | 95.8 / 94.4% |
| Roof moderate or worse | 99.1 / 99.0% | 91.5 / 90.5% | 71.1 / 78.9% |
| Damage colour the same | 99.4 / 99.5% | 98.1 / 98.2% | 94.2 / 94.8% |
| Buildings left to the CPU | 79 | 86 | 96 |

- The networks follow the full estimate as closely as the CPU's preview does at every yield, but
  the roofs at 10 kt, where they fall 8 points further.
- Both previews lose the roofs at the larger yields, as they did at 1.5 kt (80–85%): each judges a
  building by its nearest roof, and with most roofs damaged the others matter.
- The full estimate follows when the charge is let go, as at any yield.

## Left as it is

- **The explorer's sizes,** 50 kg to 500 t in four steps, as decided on 2 November 2026
  ([the explorer](explorer.md#decided-2-november-2026)). Its largest scene is Beirut cropped to
  1.5 km, which is 7 m/kg^(1/3) at 10 kt, all of it heavily damaged.
- **The surrogate's terms,** for the reason [above](#the-quick-estimate).

## Limitations

- **One city and three made-up districts.** The quick estimate and the hybrid were judged on
  Beirut alone, and the live wave's term was fitted on made-up districts and judged on Beirut.
- **BombCAD's own runs are the reference,** on 4 m cells at best, as for every fast model.
- **Glass is saturated.** Beirut's 2.5 km box is within 11.6 m/kg^(1/3) of 10 kt, so the glass,
  the quick estimate's strongest output, could not be judged at these yields. A box to 8–10 km
  would be needed.
- **A surface burst of TNT on the ground.** Nothing here covers a height of burst, weather or a
  nuclear yield.

## Future work

- **The quick estimate's impulses at 3–10 kt.** Made-up districts' runs at 3 and 10 kt with
  their envelope histories, then a refit of the cell term with them, Beirut still held out. It
  would lower the loads at these yields by 5–20%, so it is for the user to decide.
- **Glass at large yields.** A wider reference box, 8–10 km, with the far façades on coarser
  cells.
- **The live wave's arrivals** at large yields, fitted on more layouts than three.

## Sources

- C. N. Kingery and G. Bulmash, *Airblast Parameters from TNT Spherical Air Burst and
  Hemispherical Surface Burst*, ARBRL-TR-02555, US Army Ballistic Research Laboratory, 1984;
  through M. M. Swisdak, "Simplified Kingery airblast calculations", 26th DoD Explosives Safety
  Seminar, 1994, as in [validation](validation.md#kingerybulmash-the-design-practice-standard).
- Beirut's inputs and the made-up districts are as in [Beirut, 2020](beirut-2020.md) and
  [learned models](learned-models.md#the-learned-field-models-data).
