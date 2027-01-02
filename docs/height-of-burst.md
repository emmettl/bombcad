# Height of burst in the quick estimate

How the quick estimate (the façade load surrogate, [first look](surrogate-first-look.md)) treats a
charge raised above the ground. Until 2 January 2027 it took every charge as a surface burst,
however high it stood: its base is Kingery–Bulmash's hemispherical surface burst at the straight
distance from the charge to each component. The full air model has always handled a raised charge,
because it solves the air around it. The estimate now follows UFC 3-340-02's method for an air
burst, taken from the UFC's own chart data.

**Standing: approximation, not yet judged against a run.** The method is the UFC's, and the charts
are read from the data the UFC publishes, not off a drawing. The estimate's fitted terms were fitted
on charges near the ground. Nobody has yet compared the estimate for a raised charge with BombCAD's
own runs of one ([what would judge it](#what-would-judge-it)).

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

- **Under the Mach front:** Figure 2-9's or 2-10's value at the ground point below the component,
  over the surface burst's at that ground point's distance, then carried to the component's own
  distance by the surface burst's curve. Past the last angle that a curve draws (78–85°), its
  ratio to the surface burst is held.
- **The direct wave:** the free-air burst's peak. The impulse adds the wave off the ground as if it
  came from the charge's image below the ground, as much as a surface burst adds to a free-air
  burst at the image's distance. So the factors go back to exactly 1 at the foot of a wall, and to
  the surface burst as the charge comes down.
- **Between them:** the two are blended, in the log, over a band either side of the triple point:
  15% of its height, and at least 0.2 m/kg^(1/3). The Mach front also comes in gradually while its
  triple point rises from the ground to 0.2 m/kg^(1/3), so that the loads do not jump where it forms.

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

The factors on a point at the foot of a wall (peak / impulse), against a surface burst at the same
distance. Heights and ground distances are scaled, in m/kg^(1/3); a "·" marks a point nearer the
charge than where the Mach front forms, which sees the direct wave.

| Charge height \ ground distance | 0.79 | 1.19 | 1.98 | 3.17 | 4.76 | 7.94 | 15.9 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0.79 | 0.83 / 1.07 | 1.26 / 1.21 | 2.02 / 1.44 | 1.53 / 1.31 | 1.21 / 1.17 | 0.99 / 1.09 | 0.96 / 1.10 |
| 1.19 | 0.68 / 1.00 · | 0.68 / 1.00 · | 1.04 / 1.19 | 1.39 / 1.32 | 1.17 / 1.20 | 0.89 / 1.03 | 0.74 / 0.95 |
| 1.98 | 0.69 / 1.00 · | 0.69 / 1.00 · | 0.70 / 1.00 · | 1.16 / 1.16 | 2.08 / 1.32 | 1.49 / 1.19 | 0.97 / 1.07 |
| 2.78 | 0.70 / 1.00 · | 0.71 / 1.00 · | 0.71 / 1.00 · | 0.83 / 1.06 | 1.08 / 1.14 | 1.98 / 1.34 | 1.31 / 1.09 |
| 3.97 | 0.72 / 1.00 · | 0.72 / 1.00 · | 0.72 / 1.00 · | 0.73 / 1.00 · | 0.92 / 1.05 | 2.09 / 1.14 | 1.53 / 1.02 |
| 5.67 | 0.73 / 1.00 · | 0.73 / 1.00 · | 0.73 / 1.00 · | 0.73 / 1.00 · | 0.76 / 1.01 · | 1.22 / 1.07 | 1.76 / 1.02 |

A raised charge loads the ground floors less close in, where only the direct wave reaches them (a
free-air burst's peak is about 0.7 of a surface burst's). It loads them up to about twice as hard
in a ring beyond, where the Mach front has formed. Far out it is close to a surface burst again.
This is the familiar height-of-burst effect: each ground distance has a charge height that
maximises its pressure. Higher up a wall the ring starts further out, because the triple point must
first rise above the point: 0.40 m/kg^(1/3) up (4 m for 1 t), a charge 1.98 m/kg^(1/3) up gives 0.98
of the surface burst's peak at 4.76 m/kg^(1/3) out, against 2.08 at the wall's foot.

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

## What would judge it

Runs of the full air model with a raised charge over a made-up district, at two or three scaled
heights (say 0.8, 2 and 4 m/kg^(1/3)), read by `surrogate-judge` against the estimate at the same
height. That needs the Studio or a mini: the air model does not run on Linux.

## Sources

- US Department of Defense, *Structures to Resist the Effects of Accidental Explosions*, UFC 3-340-02
  (5 December 2008, with Change 2), §2-13.2, Figures 2-7, 2-9, 2-10, 2-12, 2-13 and 2-15, Problem and
  Example 2A-2. The figure data: `ufc_3_340_02_dplot_v2.zip`, published by WBDG.
