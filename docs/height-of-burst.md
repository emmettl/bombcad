# Height of burst in the quick estimate

How the quick estimate (the façade load surrogate, [first look](surrogate-first-look.md)) treats a
charge raised above the ground. Until 2 January 2027 it took every charge as a surface burst,
however high it stood: its base is Kingery–Bulmash's hemispherical surface burst at the straight
distance from the charge to each component. The full air model has always handled a raised charge,
because it solves the air around it. The estimate now follows UFC 3-340-02's method for an air
burst, taken from the UFC's own chart data.

**Standing: approximation, landed on 2 January 2027 above the full air model.** The method is the
UFC's, and the charts are read from the data the UFC publishes, not off a drawing. It was landed at
the user's decision although it does not pass the comparison with the air model
([below](#judged-against-the-air-model-2-january-2027)): it errs high, and the estimate before it
ignored a charge's height. At 2 m/kg^(1/3) up, on cells converged to 5 mm, the estimate's ground
peak is 1.34 times the model's at 1 m/kg^(1/3) out (2.34 against 1.75 of a surface burst) and
1.39 times under the Mach front at 4 out (2.27 against 1.63). The model reads below plane-shock
theory at the first point (at least 2.12), and its direct wave is 16% below the UFC's over a
surface burst; allowing for that, the estimate is still 12–20% high. The estimate's fitted terms
were fitted on charges near the ground. Off the ground the two agree within about 15%.

## What changes, and for which charges

Nothing changes for a charge whose centre stands at most 0.40 m/kg^(1/3) above the ground under it
(1 ft/lb^(1/3), the lowest charge height that the UFC's triple-point chart draws). That is 1.9 m
for 100 kg, 4.0 m for 1 t, 10.9 m for 20 t and 86 m for 10 kt. Every charge that the estimate's terms
were fitted on stood below it, and so does every sample scene. Those scenes' estimates are the same
to the bit (`HeightOfBurstTests`, "A charge at or near the ground is a surface burst, to the bit").

From 0.40 to 0.79 m/kg^(1/3) the correction grows evenly in the log of the height, so that raising
a charge changes the loads smoothly. From 0.79 m/kg^(1/3) it is taken in full.

## The method

UFC 3-340-02 (2008, with Change 2), §2-13.2 and its Problem 2A-2, describes an air burst this way.
The initial wave reflects off the ground. Past a distance that grows with the charge's height, the
incident and reflected waves merge into a Mach front, which runs out along the ground as a plane
wave, uniform in height up to the triple point (Figure 2-13). Under the triple point, the Mach
front's incident peak and impulse are the ground's reflected pressure and impulse for the charge's
scaled height and the angle of incidence (Figures 2-9 and 2-10). Above the triple point, and nearer
the charge than where the Mach front forms, a point sees the direct wave, as in free air (Figure
2-7), and then the wave off the ground, apart and later (Figure 2-12b).

`HeightOfBurst.factors` gives, for each envelope component, the raised charge's incident peak and
impulse over a surface burst's (Figure 2-15) at the same distance:

- **Under the Mach front, and at the ground before it forms:** Figure 2-9's or 2-10's value at the
  ground point below the component,
  over the surface burst's at that ground point's distance, then carried to the component's own
  distance by the surface burst's curve. Past the last angle that a curve draws (78–85°), its
  ratio to the surface burst is held. Before the Mach front forms, those figures give the ground's
  own reflected pressure and impulse, and a point at the ground takes them, because the wave off the
  ground meets the direct wave there (since the [air model's comparison](#judged-against-the-air-model-2-january-2027)).
- **The direct wave:** the free-air burst's peak. The impulse adds the wave off the ground as if it
  came from the charge's image below the ground, as much as a surface burst adds to a free-air
  burst at the image's distance. So the factors go back to exactly 1 at the foot of a wall, and to
  the surface burst as the charge comes down.
- **Between them:** the ground's values hold up to the triple point (before the Mach front forms,
  at the ground only) and give way, in the log, to the direct wave's over a band above it: 30% of
  the triple point's height, and at least 0.2 m/kg^(1/3). Figure 2-9 runs on without a break where
  the Mach front forms, so the loads do not jump there.

`FacadeLoadSurrogate.base` multiplies its surface burst's incident peak and impulse by those
factors. It then takes the reflected values at the scaled distance whose surface burst has that
incident value, so that the reflection goes with the pressure. Under the Mach front, a component
faces it as it faces the charge in plan (`Features.planCosIncidence`), because the front runs level
along the ground. A roof meets it side on. The fitted terms (the buildings in the way, the street,
the cells) apply as before.

### The charts

`Scripts/height-of-burst/tabulate.py` reads the DPlot files published with Change 2
(`ufc_3_340_02_dplot_v2.zip` on [WBDG](https://www.wbdg.org/), folder `Plots`, files 02_007,
02_009, 02_010, 02_013 and 02_015) and writes `Sources/BlastModel/HeightOfBurstCurves.swift`.
Figures 2-9 and 2-10 are kept at the data's 200 angles. Figure 2-13 is resampled at 60 distances;
the free-air and surface curves are kept as the data give them. Every resampled curve reproduces
the data's 200 points within 0.33%. The data do not label Figures 2-9 and 2-10's curves; their
charge heights are printed on the figures (0.3, 0.6, 0.8, 1.9, 3.0, 5.3, 7.2, 8.9, 11.9 and
14.3 ft/lb^(1/3); 0.5, not 0.6, on Figure 2-10). At 0° each curve's value matches Figure 2-7's
normally reflected pressure or impulse at that height within 10% (the 0.5 curve's impulse matches
at 0.5, not 0.6), which confirms the labels.

Figure 2-13's curves start where their triple point is already 0.1–0.4 ft/lb^(1/3) up. Before
its start, each curve's first fifth is carried straight back to the ground, but no nearer the charge
than 38° from under it. The curve for 7 ft/lb^(1/3) starts almost level, and carried back alone
would put the Mach front's start at 16°. The other curves give 38–53°, the range usually quoted for
where Mach reflection begins. Past its end, each curve is carried on along its last stretch.

### Against the UFC's worked example

Example 2A-2 of UFC 3-340-02 takes a charge 3.08 ft/lb^(1/3) up at 73.3° from under it. It reads
10.1 psi and 9.2 psi ms/lb^(1/3) off the printed Figures 2-9 and 2-10. The data give 10.9 psi and
9.6 psi ms/lb^(1/3) there, 8% and 4% above the example's readings by eye
(`HeightOfBurstTests`, "UFC 3-340-02 Example 2A-2").

## What it gives

The factors at the foot of a wall (peak / impulse), against a surface burst at the same distance,
since the air model's comparison. Heights and ground distances are scaled, in m/kg^(1/3).

| Charge height \ ground distance | 0.79 | 1.19 | 1.98 | 3.17 | 4.76 | 7.94 | 15.9 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0.79 | 3.10 / 1.68 | 2.62 / 1.50 | 2.02 / 1.44 | 1.53 / 1.31 | 1.21 / 1.17 | 0.99 / 1.09 | 0.96 / 1.10 |
| 1.19 | 1.95 / 1.69 | 1.68 / 1.55 | 1.53 / 1.41 | 1.39 / 1.32 | 1.17 / 1.20 | 0.89 / 1.03 | 0.74 / 0.95 |
| 1.98 | 2.30 / 1.72 | 2.39 / 1.70 | 2.50 / 1.60 | 2.42 / 1.44 | 2.08 / 1.32 | 1.49 / 1.19 | 0.97 / 1.07 |
| 2.78 | 2.01 / 1.66 | 2.08 / 1.68 | 2.30 / 1.67 | 2.50 / 1.59 | 2.40 / 1.49 | 1.98 / 1.34 | 1.31 / 1.09 |
| 3.97 | 1.71 / 1.46 | 1.77 / 1.47 | 1.87 / 1.44 | 2.04 / 1.36 | 2.21 / 1.26 | 2.09 / 1.14 | 1.53 / 1.02 |
| 5.67 | 1.51 / 1.33 | 1.51 / 1.34 | 1.52 / 1.34 | 1.58 / 1.29 | 1.67 / 1.20 | 1.77 / 1.13 | 1.76 / 1.02 |

The same, 0.40 m/kg^(1/3) up a wall (4 m for 1 t); a "·" marks a point above the ground's reach,
which sees the direct wave:

| Charge height \ ground distance | 0.79 | 1.19 | 1.98 | 3.17 | 4.76 | 7.94 | 15.9 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0.79 | 0.70 / 1.11 · | 0.68 / 0.94 · | 1.52 / 1.29 | 1.46 / 1.28 | 1.19 / 1.16 | 0.98 / 1.09 | 0.96 / 1.10 |
| 1.98 | 0.68 / 0.91 · | 0.69 / 0.92 · | 0.70 / 0.95 · | 0.71 / 0.97 · | 1.34 / 1.16 | 1.47 / 1.17 | 0.97 / 1.07 |
| 3.97 | 0.71 / 0.96 · | 0.71 / 0.96 · | 0.72 / 0.96 · | 0.72 / 0.97 · | 0.73 / 0.98 · | 0.76 / 0.99 · | 1.52 / 1.01 |

At the foot of a wall, a raised charge gives 1.5 to 3 times a surface burst's peak close in, where
the direct wave and the wave off the ground meet, and far out it is close to a surface burst
again. Higher up a wall, close in, only the direct wave arrives (a free-air burst's peak, about 0.7
of a surface burst's), and the ground's values start further out, where the Mach front's triple
point has risen above the point.

The quick estimate's own test scene (a 20 m cube 40 m from 1 t) puts 1.24 times the surface
burst's peak, and 1.28 times its impulse, on the front's lowest strip when the charge is raised from
1 m to 12 m (`HeightOfBurstTests`, "The quick estimate carries a raised charge"; the test asks for
more than 1.1).

## Limitations

- **Not judged against a run.** The estimate's terms for the buildings in the way, the street and
  the cells were fitted on charges near the ground. How they combine with a raised charge is
  untested.
- **Level ground.** The charge's height is taken above the ground under it. On a hillside, the
  ground under each component is ignored for the Mach front.
- **Shielding by the line of sight.** The buildings in the way are still counted along the straight
  line from the charge, which passes over them from a raised charge. A Mach front running along the
  ground is shielded more like a surface burst's wave than that.
- **Outside the charts.** Above 2.78 m/kg^(1/3) (7 ft/lb^(1/3)) the triple point's path is the
  highest curve scaled up with the charge's height, and such loads are marked as outside the fit.
  Above 5.67 m/kg^(1/3) (14.3 ft/lb^(1/3)) Figures 2-9 and 2-10 are held at their highest curve.
  A 10 kt charge leaves the triple-point chart above 600 m, and the pressure charts above 1.2 km.
- **Where it does not reach yet.** The live drag's GPU preview (`LiveDrag.metal`, `predictLoad`)
  still takes a surface burst while the charge is dragged; the quick estimate made when it is let
  go carries the height. Charge inference (`ChargeInference`) keeps surface bursts. Neither could
  be built here: they need a Mac.
- **The UFC's own approximations.** The Mach front is taken as uniform up to the triple point, and
  the direct and ground waves above it as separate. The image's impulse added above the triple
  point is this model's assumption, not the UFC's; it makes a point at the ground's level take the
  same impulse from either side of the triple point.

## Judged against the air model (2 January 2027)

`blastbench hob` runs a 1 kg TNT charge over rigid, level, open ground in the full air model, once
on the ground and once at each of 0.8, 2 and 4 m/kg^(1/3). Gauges along the ground (a quarter of a
cell up) and 0.4 m up read each run's incident peak and positive impulse out to 7 m. The raised
charge's value over the surface burst's at the same straight distance, in the same air, is the
model's factor, and is set beside `HeightOfBurst.factors`. A quarter of the air is solved, with
mirror faces through the charge's vertical axis. Run on the Studio (`makeAirSolver`, the balloon
start), in gpu-slot, at 4 cm and 2 cm cells; 2 to 4 minutes a run at 2 cm.

The air is resolved for this purpose. At 2 cm the surface burst's ground peak is 0.93–0.98 of
Kingery–Bulmash's from 1 to 8 m, and its impulse 0.94–1.04. Every factor below moves by at most
5% between 4 cm and 2 cm cells (by at most 0.09 in the factor, at the nearest gauge).

Peak factors at 2 cm cells, the air model's and the estimate's (model / estimate); "M" marks a
point that the estimate puts under the Mach front:

| Charge height, gauge height \ ground distance, m/kg^(1/3) | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0.8, on the ground | 1.77 / 0.97 | 1.22 / 2.01 M | 1.17 / 1.58 M | 1.14 / 1.33 M | 1.13 / 1.18 M | 1.12 / 1.08 M | 1.11 / 1.02 M |
| 0.8, 0.4 up | 0.59 / 0.68 | 0.84 / 1.01 | 1.10 / 1.50 M | 1.10 / 1.29 M | 1.10 / 1.16 M | 1.10 / 1.07 M | 1.09 / 1.01 M |
| 2, on the ground | 1.69 / 0.69 | 1.66 / 0.70 | 1.68 / 1.04 | 1.59 / 2.16 M | 1.54 / 2.04 M | 1.49 / 1.83 M | 1.44 / 1.64 M |
| 2, 0.4 up | 0.58 / 0.68 | 0.62 / 0.70 | 0.74 / 0.71 | 0.96 / 0.72 | 1.11 / 1.08 | 1.27 / 1.71 M | 1.34 / 1.61 M |
| 4, on the ground | 1.52 / 0.72 | 1.51 / 0.72 | 1.54 / 0.72 | 1.57 / 0.81 | 1.61 / 0.96 | 1.67 / 1.18 | |
| 4, 0.4 up | 0.63 / 0.71 | 0.66 / 0.72 | 0.70 / 0.72 | 0.84 / 0.73 | 0.96 / 0.73 | 1.06 / 0.74 | 1.15 / 0.74 |

The impulse factors differ less: on the ground the model gives 1.1–1.7 where the estimate gives
1.0–1.4, and 0.4 m up 0.84–1.17 against 0.74–1.30.

What the runs show:

- **At the ground, before the Mach front forms, the estimate is low by a factor of 2 to 2.4.** It
  gives a point at the ground there the free-air burst's direct wave (0.69–0.72), but at the
  ground the wave off it arrives with the direct wave, and the model reads 1.5–1.8 of a surface
  burst. The UFC's own Figure 2-9 gives the ground's reflected pressure at every angle, not only
  under the Mach front. The foot of a wall sees this merged wave.
- **The Mach front's gain is smaller in the air model than in the estimate.** The estimate's ring
  of up to 2.0–2.2 times a surface burst's peak (0.8 m/kg^(1/3) up at 2 m/kg^(1/3) out; 2 up at 4
  out) is 1.2–1.6 in the model, converged in the cell size. 0.4 m up, the estimate's 1.5–1.7 is
  1.1–1.3. Which is nearer the truth is not settled here: the UFC's charts come from tests, and
  the air model's Mach stem has not been checked against a measured one.
- **Above the triple point, off the ground, the two agree within about 15%** (0.58–0.74 against
  0.68–0.72 close in), which confirms the direct wave's treatment there.

So the height of burst was not landed then. What it needed: take the ground's values from Figure 2-9 at
every angle where a point is within the ground wave's reach, not only under the Mach front; and
decide, with a measured Mach stem if one can be found, whether the estimate's ring should follow
the UFC's charts or the air model. The study's numbers are in
`$BOMBCAD_DATA/scratch/hob/dx0.02.csv` and `dx0.04.csv` (`blastbench hob --out`).

### Revised: the ground's values before the Mach front forms (2 January 2027)

The first problem is agreed and fixed. Before the Mach front forms, a point at the ground now takes
Figure 2-9's and 2-10's values, the ground's own reflected pressure and impulse, rather than the
free-air wave's. They give way to the direct wave's over 0.2 m/kg^(1/3) above the ground, where the
air model already read the direct wave (0.58–0.74, against the estimate's 0.68–0.72). Figure 2-9
is continuous where the Mach front forms, so the ramp that brought the Mach front in slowly is gone.
`HeightOfBurstTests`, "Before the Mach front forms, a wall's foot takes the ground's reflected
pressure", pins it.

The estimate at the study's gauges, peak factors on the ground, set against the air model's at 2 cm
(model / estimate):

| Charge height \ ground distance, m/kg^(1/3) | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0.8 | 1.77 / 2.80 | 1.22 / 2.01 | 1.17 / 1.58 | 1.14 / 1.33 | 1.13 / 1.18 | 1.12 / 1.08 | 1.11 / 1.02 |
| 2 | 1.69 / 2.34 | 1.66 / 2.52 | 1.68 / 2.47 | 1.59 / 2.27 | 1.54 / 2.04 | 1.49 / 1.83 | 1.44 / 1.64 |
| 4 | 1.52 / 1.73 | 1.51 / 1.87 | 1.54 / 2.01 | 1.57 / 2.14 | 1.61 / 2.21 | 1.67 / 2.22 | |

0.4 m/kg^(1/3) up, the estimate now reads 0.68–0.74 wherever the ground's reach ends below the gauge
and 1.0–1.8 under the Mach front, as before.

**What the evidence says about the Mach ring.** The estimate's ground peaks are now 1.2–1.5 times
the model's on both sides of where the Mach front forms, and the gap is no larger under the front
than before it. Before it forms, at these angles, the reflection is regular, and plane-shock
theory settles the ground's peak. Rankine–Hugoniot's normal reflection of the free-air wave (Figure
2-7's incident peak, γ = 1.4) is a lower bound there, because oblique regular reflection rises above
normal toward the angle at which it detaches. As a share of the surface burst's peak:

| Charge height, ground distance, m/kg^(1/3) | Angle | Normal reflection (lower bound) | Figure 2-9 | Air model, 2 cm |
| --- | --- | --- | --- | --- |
| 4, 1 | 14° | 1.69 | 1.73 | 1.52 |
| 2, 1 | 27° | 2.12 | 2.34 | 1.69 |
| 4, 3 | 37° | 1.63 | 2.01 | 1.54 |
| 2, 2 | 45° | 1.89 | 2.52 | 1.66 |

Figure 2-9 sits at or above the lower bound, as theory asks. The air model sits 6–20% below it. So
the air model under-reads the reflected peak at the ground on these cells, where the answer is
known. That matches its own record: 1 kg reflected square on off rigid ground (`blastbench closeair`,
[validation](validation.md)) read 55–66% of Kingery–Bulmash's reflected peak at Z 0.5–1 on 20 mm
cells, and 92–94% at Z 0.5 on 5 mm, so the reflected peak was still rising with the mesh well past
a 5% change between two cell sizes. The same shortfall would lower the model's Mach stem by a similar
share. The evidence therefore does not favour the air model's ring over the UFC's. The UFC's
figures rest on tests and agree with theory where theory applies. The estimate keeps them.

What is not settled: whether all of the 1.3–1.6 gap in the ring (2 m/kg^(1/3) up at 4–5 out: 2.27
and 2.04 against 1.59 and 1.54) is the model's resolution, since it is a little larger there than
the 1.2–1.4 before the front forms. Two runs on the Studio would say:

1. The ground gauge at 2 m/kg^(1/3) up, 1 out, on 1 cm cells (or 2 cm refined twice near the
   ground). Theory says at least 2.12; if the model climbs toward it, its resolution is the gap.
2. The same refinement at 4 and 5 out, under the Mach front. If the model rises by the same share,
   the UFC's ring stands; if it stays near 1.6 while point 1 reaches theory, the ring is too high,
   and the estimate should lower it toward the model.

### The finer reruns: the gap is not the cells (2 January 2027)

The two runs asked for above, on the Studio: `blastbench hob --heights 2 --dx 0.02 --range 5.5
--refine 2 --refine-levels 1` and `--refine-levels 2`, so 1 cm and 5 mm cells at the shocks (the
ground gauges a quarter of the finest cell up; the surface burst refined alike). About 2.5 to
3 minutes a run. Peak factors on the ground, 2 m/kg^(1/3) up, the air model's at each cell size
against the revised estimate:

| Ground distance, m/kg^(1/3) | 2 cm | 1 cm | 5 mm | Estimate |
| --- | --- | --- | --- | --- |
| 1 (regular reflection; theory at least 2.12) | 1.69 | 1.73 | 1.75 | 2.34 |
| 2 | 1.66 | 1.71 | 1.75 | 2.52 |
| 3 | 1.68 | 1.73 | 1.75 | 2.47 |
| 4 (Mach front) | 1.59 | 1.62 | 1.63 | 2.27 |
| 5 (Mach front) | 1.54 | 1.54 | 1.54 | 2.04 |

The model's values move by at most 4% from 2 cm to 5 mm cells and have stopped moving: at 1 out
it reaches 1.75, not 2.12. So the air model's shortfall is not its resolution, and by the test set
above this does not settle the ring either way: both the point before the front and the ring stay
low together, by 1.3 to 1.4 times.

What does explain much of it is the raised charge's own wave. 0.4 m/kg^(1/3) up, where a gauge sees
the direct wave alone, the model reads 0.57–0.61 of its own surface burst at 5 mm, against the
UFC's 0.68–0.70 (Figures 2-7 over 2-15). The model's ground is perfectly rigid, so its surface burst
is a free-air burst of twice the mass, where the UFC's (and Kingery–Bulmash's) is 1.8 times over
real ground; that alone lowers the model's free-air-over-surface ratio by about 6%, and the rest
(about 10%) is not explained here. Divided by the model's direct wave (0.57 against 0.68), its ground
peak at 1 out becomes about 2.09, close to theory's 2.12, and at 4 out about 1.94, against the
estimate's 2.27. So, measured against the model's own direct wave, the estimate reads about 12%
high before the front forms and 15–20% high in the ring.

The comparison with the full air model has not passed, and the estimate was landed with this gap stated (above). What would settle it: a free-air
run of the model against Figure 2-7 (a charge with no ground), to find where the model's direct
wave loses its 16%; and then this comparison made over a ground that reflects as the UFC's does, or
with each factor taken over the model's own free-air burst. The runs' numbers are in
`$BOMBCAD_DATA/scratch/hob/ref1.csv` and `ref2.csv`.

## What would judge it

Runs of the full air model with a raised charge over a made-up district, at two or three scaled
heights (say 0.8, 2 and 4 m/kg^(1/3)), read by `surrogate-judge` against the estimate at the same
height. That needs the Studio or a mini: the air model does not run on Linux.

## Sources

- US Department of Defense, *Structures to Resist the Effects of Accidental Explosions*, UFC 3-340-02
  (5 December 2008, with Change 2), §2-13.2, Figures 2-7, 2-9, 2-10, 2-12, 2-13 and 2-15, Problem and
  Example 2A-2. The figure data: `ufc_3_340_02_dplot_v2.zip`, published by WBDG.
