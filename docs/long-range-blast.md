# A blast carried far through the weather

How the air's temperature and wind, changing with height, carry a large surface burst's blast
tens of kilometres: bending it down to the ground downwind or under an inversion, where it breaks
glass beyond where still air would, and lifting it off the ground upwind or in the afternoon's
lapse. BombCAD's other far-field models (the [hybrid far field](hybrid-far-field.md), the façade
surrogate and Kingery–Bulmash) all take the air as still and uniform, and stop at about 3 km.

**Standing: illustrative, unvalidated.** The propagation is standard outdoor-acoustics method,
checked here against closed forms and an independent Python reference, but it has not been
compared with a single measured blast record. Use it to see how much, and which way, the weather
could move a large blast's far field, not for safety distances.

It is in BlastModel (`Sources/BlastModel/LongRangeBlast.swift`), headless only for now:
`blastmodel long-range` (below). The app does not use it yet.

## The model

1. **The still-air blast** at each range (`LongRangeBlast.stillAir`): Kingery–Bulmash's
   hemispherical surface burst out to 40 m/kg^(1/3), where its curves end, and beyond that a weak
   spherical shock. Its peak falls as 1/(R √ln(R/R₀)), its positive duration grows as
   √ln(R/R₀), and its positive impulse falls as 1/R (Whitham, §9.1). R₀ is set so the peak's
   slope meets Kingery–Bulmash's at 40 (−1.38 there), and the shock arrives at the speed of sound.
   At 1 kt this gives 1.75 kPa at 5 km, 313 Pa at 20 km and 90 Pa at 60 km.
2. **The air along one bearing** (`LongRangeBlast.Profile`): the effective sound speed, which is
   the speed of sound plus the wind's component along the bearing, against height. It can come
   from the standard atmosphere's lapse rate with the [cloud model's](fireball-rise.md) power-law
   wind, or from a measured sounding (`CloudSounding`, the University of Wyoming's CSV). In a
   sounding the temperature is made virtual by the humidity, and above the sounding's top the
   air is held as at its top.
3. **The propagation** (`LongRangeBlast.field`): the wide-angle (Padé (1,1)) parabolic equation,
   solved by Crank–Nicolson at each frequency over flat rigid ground (Salomons, chapters 5 to
   7). It uses ten points a wavelength in height and half a wavelength a range step, starts from
   Salomons's wide-angle Gaussian with its image in the ground, and has an absorbing layer 50
   wavelengths deep above a solved height of 4 km. The same equation is solved in uniform air at
   the ground's sound speed, and the ratio of the two fields is what the layered air does at that
   frequency: its loss or gain, and its delay.
4. **The wave received** (`LongRangeBlast.blast`). The still-air wave is a Friedlander wave with
   the still-air peak, duration and impulse. Its negative phase is cut where its integral returns
   to zero, because a far-field wave carries no net impulse (an N wave in the limit). The ratios
   are applied to that wave's spectrum, which is known in closed form, and summed back into a
   wave. The wave is read for its peak, its largest positive impulse and its arrival (where it
   first reaches half its peak). Each is then scaled by the same reading of the still wave on the
   same band of frequencies, so the band's own rounding of the shock cancels. The band runs to 8
   over the nearest range's duration, capped at 20 Hz, with a Gaussian taper. The time window
   holds the wave and any arrival as early or late as the fastest or slowest air allows.

The wave's shape after it travels is the linear one. Arrivals that grazed a caustic come in with
their shape turned (a U wave), and several arrivals can overlap. No nonlinear steepening is
followed on the refracted paths, which is fair once the wave is a few kilopascals or less.

## Checks

On Linux, `swift test --filter LongRangeBlastTests` and `python3 Scripts/reference/test-long-range.py`.

- **The still air carries on past Kingery–Bulmash** with no step (peak, impulse and duration
  within 1% either side of 40 m/kg^(1/3)), its peak falling between R^−1 and R^−1.4 beyond.
  Reed's review draws R^−1.2 through measured long-range overpressures (below); the weak-shock law gives −1.24 at 1 kt between 5 and 20 km.
- **Uniform air over rigid ground** reproduces the exact direct and ground-reflected waves,
  e^{ikR₁}/R₁ + e^{ikR₂}/R₂, within 0.5 dB at 10 Hz, 30 m up, from 0.5 to 4 km, interference
  included. In uniform air the blast is left exactly as it was.
- **Against Reed's focus factors** (limitation 1): inversion and downwind gains of 1.6 to 2.4
  against his typical 2 and extreme 3 for a surface inversion.
- **Arrivals against rays.** In still air whose sound speed rises 5 m/s a km, each ray coming back
  down is a chain of circular arcs whose times are known in closed form. At 40 km from 100 t, the
  received wave's first two arrivals come 1.61 and 0.47 s before a straight path would, against
  the rays' 1.63 and 0.42 s. At 10 and 20 km the later hops merge into one arrival, as the rays'
  spacing of under 0.2 s says they should. Steeper rays than about 30° are beyond the wide-angle
  equation: at a gradient of 20 m/s a km the first hop to 20 km (30°) came 0.16 s late.
- **An independent Python reference** (`Scripts/reference/long_range.py`). It has a
  layer-by-layer exact-arc ray tracer, which matches the closed form to 0.1 ms, and its own plain
  implementation of the same parabolic equation. Both equations give the same ratio at 2 Hz in a
  surface inversion to four figures, at 5, 10 and 20 km. This checks the Swift solver's code,
  not the method, because both implement the same equation.

## What it shows

Peak and positive impulse over the still air's, for a charge 2 m up and receivers 2 m up
(`blastmodel long-range --ranges 2000,5000,10000,20000,40000`). The first column of each pair
is 1 kt and the second 10 kt:

| Air | 5 km peak | 10 km peak | 20 km peak | 40 km peak | 20 km impulse |
|---|---|---|---|---|---|
| Still, no lapse | 1.00, 1.00 | 1.00, 1.00 | 1.00, 1.00 | 1.00, 1.00 | 1.00, 1.00 |
| Standard lapse, 6.5 K/km | 0.86, 0.89 | 0.69, 0.74 | 0.44, 0.52 | 0.18, 0.25 | 0.69, 0.74 |
| Lapse, 5 m/s wind (at 10 m), downwind | 1.43, 1.19 | 1.76, 1.32 | 1.89, 1.42 | 1.43, 1.15 | 0.94, 0.92 |
| Lapse, 5 m/s wind, upwind | 0.64, 0.72 | 0.46, 0.56 | 0.25, 0.35 | 0.08, 0.15 | 0.51, 0.63 |
| Lapse, 8 K inversion over the lowest 300 m | 1.61, 1.36 | 2.06, 1.62 | 1.93, 1.66 | 1.70, 1.02 | 0.57, 0.79 |
| Las Vegas, 15 June 2024, 12 UTC sounding, eastward | 1.68, 1.40 | 2.44, 1.92 | 2.10, 1.93 | 2.09, 1.58 | 0.75, 0.42 |
| Same, westward | 0.67, 0.74 | 0.49, 0.66 | 0.54, 0.64 | 0.17, 0.30 | 0.65, 0.74 |
| Las Vegas, 16 June 2024, 00 UTC sounding, eastward | 1.15, 1.05 | 1.19, 1.03 | 1.23, 0.98 | 1.05, 0.62 | 0.55, 0.67 |
| Same, northward | 1.00, 0.84 | 0.77, 0.80 | 0.54, 0.44 | 0.16, 0.22 | 0.45, 0.57 |

So the same burst's peak at 20 km can differ by a factor of about 8 between downwind and upwind
in a light wind. In one early-morning sounding it differs by about 4 between east and west, and
eastward it falls from 2.10 in the morning to 1.23 by late afternoon. At 1 kt, a peak of 313 Pa at 20 km in still air is 590 Pa downwind and 80 Pa upwind. The
largest gains, about 2 to 2.5, come from a surface inversion or a wind that grows with height.
The sharpest losses come upwind and in the lapse of a hot afternoon. The positive impulse gains
less than the peak and often falls, because refraction splits the wave into arrivals of their
own whose positive phases are shorter. For glass, which these pressures and durations load
nearly quasi-statically, the peak is what matters.

One run, five ranges, takes 5 to 17 s on eight cores of the cloud box (Linux, release build).

## Limitations

1. **Unvalidated.** No measured far-field record with its weather has been compared. Reed's
   review of long-range airblast (below, figure 8) gives the focus factor over a calm,
   uniform atmosphere's overpressure as typically 2 and at most 3 under a surface inversion,
   and 1.6 typically and 4 at most under a jet stream. The gains here under inversions and
   downwind, 1.6 to 2.4, sit in that range. He also found calibration shots fired minutes apart
   unrepeatable by a factor of 1.6 (geometric standard deviation), which is the scatter a
   single weather profile cannot give. A paper for the 17th DoD Explosives Safety Seminar
   recommends a magnification of 3.6 for design; it was read only in a search summary.
2. **Kingery–Bulmash is taken as still air.** Its curves are fitted to field shots made in
   whatever weather they had, so at the far end, where refraction starts to matter, part of it
   may be counted twice. Beyond 40 m/kg^(1/3) the still air is a law, not data.
3. **ANSI/ASA S2.20** (*Estimating airblast characteristics for single point explosions in air*)
   has a section on refracted atmospheric propagation and on long-range decay. It is the
   standard to check against, but it is not open, so nothing here uses it or has been checked
   against it.
4. **The ground is flat and rigid.** Terrain, soft ground and the sea are left out. At the
   blast's low frequencies most ground is nearly rigid, but grass and snow take a little at the
   upper end.
5. **No turbulence.** Turbulence scatters sound into shadows, so the deepest losses upwind are
   too deep.
6. **The wind is taken as a change of sound speed** (the effective-sound-speed approximation),
   which is fair for winds far slower than sound, and only its part along the bearing counts.
7. **The solved height is 4 km, and rays steeper than about 30° are beyond the equation.**
   Returns from the stratosphere (150 to 250 km) and the thermosphere need the air to 50 km and
   more, and a sounding does not reach that far. Ranges beyond about 60 km are not supported.
8. **One bearing at a time**, a point charge on the ground, and receivers at one height. No air
   burst yet: the thread "Add height of burst to quick estimate" works on that.
9. **Not for a nuclear burst**: the still-air wave is a TNT surface burst's.

## Next

- Wire it to the app: a map of the far field's peak by bearing, from the scene's sounding or
  wind, and the glass chances from it, out past the hybrid far field's 3 km.
- Check it against measured far-field records with their weather. Candidates are the large ANFO
  shots (Minor Scale, Misty Picture and Distant Image, whose microbarograph records are in DNA
  reports on DTIC) and Reed's Sandia records. Beirut has no open sounding for 4 August 2020:
  its station's record in NOAA's radiosonde archive (IGRA) ends in 2007, and the University of
  Wyoming has none for it or Bet Dagan that day. The nearest are Cyprus's (Larnaca, Athalassa),
  200 km away over the sea, or a reanalysis (ERA5, which needs an account).
- Chelyabinsk, 2013: about 500 kt released over a path about 30 km up, with windows damaged in
  about 7,230 buildings and surveyed village by village (Popova et al.; Brown et al.). It needs
  an air burst, a moving source and the air to 50 km.

## Sources

- K. E. Gilbert and M. J. White, "Application of the parabolic equation to sound propagation in
  a refracting atmosphere", *J. Acoust. Soc. Am.* 85, 630–637, 1989: the Crank–Nicolson
  parabolic equation outdoors.
- E. M. Salomons, *Computational Atmospheric Acoustics*, Kluwer, 2001: the wide-angle equation,
  its starter and absorbing layer, and the effective sound speed.
- A. D. Pierce, *Acoustics: An Introduction to Its Physical Principles and Applications*, 3rd
  ed., Springer, 2019 (open access): ray acoustics in stratified moving air, and caustics.
- G. B. Whitham, *Linear and Nonlinear Waves*, Wiley, 1974, §9.1, and L. D. Landau and E. M.
  Lifshitz, *Fluid Mechanics*, §102: the weak spherical shock's decay.
- J. W. Reed, "Review: Airblast effects", Sandia Laboratories (OSTI ETDEWEB 20768851): the
  1951 Las Vegas window damage from ducting, atmospheric focus factors (figure 8), long-range
  decay as R^−1.2 and the 1.6 scatter of calibration shots. "Airblast from Plowshare projects"
  (OSTI ETDEWEB 20699893), read only in a search summary.
- ANSI/ASA S2.20-1983 (R2025), *Estimating Airblast Characteristics for Single Point Explosions
  in Air, with a Guide to Evaluation of Atmospheric Propagation and Effects*. Not consulted.
- C. N. Kingery and G. Bulmash, ARBRL-TR-02555, 1984, through Swisdak's fit, as in
  [validation](validation.md#kingerybulmash-the-design-practice-standard).
- O. P. Popova et al., "Chelyabinsk airburst, damage assessment, meteorite recovery, and
  characterization", *Science* 342, 1069–1073, 2013, and P. G. Brown et al., "A 500-kiloton
  airburst over Chelyabinsk and an enhanced hazard from small impactors", *Nature* 503, 238–241,
  2013.
- Soundings: Samples/Soundings (Las Vegas, station 72388, from the University of Wyoming).
