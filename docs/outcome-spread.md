# A spread of outcomes: other ways it could go

Stage 1 of emmettl/bombcad-work#120, 24 December 2026, written on the Linux cloud box. The model and
its words are in BlastModel and tested there; the explorer's controls are written but not yet built
or seen, because this box has no Metal or SwiftUI. Illustrative, as the layers it draws from are.

The issue asks for "several plausible results at once": a handful of outcomes side by side or as a
flicker, so that the uncertainty is seen rather than read as a chance. This stage does it with what
the app already has, the quick estimate's own draws, and no new learned model.

## What it shows

The full quick estimate, made once the charge is let go, already draws every glazed side's glass
and every building's walls 100 times over what is not known: the charge's yield (by default known
to within a factor of 1.5 nine times in ten), each building's glass and wall strength, and the
surrogate's scatter about the runs it was fitted to
([glass by chance](glass-probability.md), [the walls' and roofs' chances](building-envelopes.md)).
The chances the views colour by are those draws counted. The draws themselves were thrown away.

They are now kept (`look(spread:)`, `OutcomeSpread`). Each draw is a whole district in one
possible version, its glass and walls drawn with the same yield and building strengths. The draws
are ranked by how much they break and five are picked, at the 10th, 30th, 50th, 70th and 90th of
the 100. Each picked draw stands for a fifth of them, and the middle one is the most typical. They
are ranked by what the layer shows: by the glass (each side counted none broken 0, some broken ½,
blown in 1, as the explorer's colours are), by the buildings whose walls are damaged moderately or
worse, or, once a glass is tried, by the glass thrown deep into the rooms (past 3 m, GSA's
condition 3b).

In the explorer, on the Glass and Walls layers, **Show other ways it could go** colours the
buildings by one picked draw instead of the chances, with a row to choose from Mildest to Worst and
**Show them in turn** to step through them once a second (left out under Reduce Motion). Three
lines go with it, for example on the made-up square with its default 500 kg charge:

> Five of the 100 ways it could go that the estimate tried, from milder to worse. Each stands for
> an equal share of them, and the middle one is the most typical.
> Windows break out to about 200 m from the charge in the mildest and 240 m in the worst.
> What changes between them is what nobody knows beforehand: the charge's true size (here 0.66 to
> 1.4 times the size given), how strong each building's glass and walls are, and the estimate's
> own scatter.

and its standing: "This is the spread of our quick estimate, not of a real event: it shows how much
the answer moves with what nobody knows beforehand. The estimate's own errors, in each layer's
'How sure?', come on top."

Keeping the draws does not change the chances: a test checks that the chances with and without
them are identical, and that the kept draws, counted, give the chances back. A preview while
dragging keeps none, since its few draws are not the estimate's.

## What the square and the street show

Measured on this box with the made-up square (398 buildings, 1,199 glazed sides) and street (781
buildings, 1,683 sides), each with its default 500 kg charge on 2 m cells, 100 draws:

| Scene, yield spread | Windows break out to, mildest to worst | Sides blown in | Buildings with walls damaged | Yield of the picked draws |
|---|---|---|---|---|
| Square, within ×1.5 | 200–240 m | 132–279 | 70–114 (ranked by walls) | 0.66–1.4 times |
| Street, within ×1.5 | 170–220 m | 200–351 | 305–448 (ranked by walls) | 0.68–1.5 times |
| Square, yield known exactly | about 220 m in each | 173–192 | 86–97 (ranked by walls) | 1 |

Ranked by the glass, unless the walls are named. The chances on the square give 210 m for the same
reach and 91 buildings expected to have their walls damaged, which the middle outcomes match.

**The yield is nearly all of it.** With the yield uncertain, the mildest picked draw has a charge
about a third smaller than given and the worst about two fifths larger, and the reach moves by a
fifth. With the yield known exactly, the district's totals hardly move: the reach stays at about
220 m and the walls are damaged at 86 to 97 buildings. The strengths and the surrogate's scatter
are drawn separately for each building and side, so across a district they cancel: the flicker then
shows which buildings break changing from one draw to the next, not how much breaks.

## Limitations

- **The estimate's spread, not the event's.** The draws cover the yield, the strengths and the
  surrogate's scatter about BombCAD's runs. They do not cover the runs' own errors against
  measurement, nor a bias shared by every building, which is what the layers' "How sure?" lines
  describe.
- **Independent draws understate a shared error.** By default each side's load error is drawn on
  its own. A real error of the estimate is partly shared across a district (the same wave, the same
  fit), so with the yield known the spread of the district's totals shown here is likely too narrow.
  A shared load error was built as an option and adopted at 0.06 on 25 December 2026
  ([below](#a-shared-load-error-an-option-25-december-2026)).
- **Glass and walls move together only through the yield and strengths.** Within one draw a side's
  load error is drawn separately for its glass and for its walls, as the chances always have been,
  so a side can break its glass at the low end of its load and damage its walls at the high end.
- **The close calls are not in it.** Buildings refined by the close calls (`refineCloseCalls`) take
  the refined chances, but the outcomes are still the quick estimate's own draws.
- **Five draws of 100.** A draw is one version, not a forecast. The 10th and 90th leave a fifth of
  the draws outside the range shown.
- **Not built or seen yet.** The explorer's toggle, picker and words are unbuilt here; the colours
  reuse the explorer's warm scale and codes, which are unchanged. The cost of keeping the draws was
  not measurable on this box's debug build; it should be timed on the Mac.

## A shared load error, an option (25 December 2026)

**What it does.** `Uncertainty.sharedLoadLogSD` (the environment's `BOMBCAD_SHARED_LOAD_SD` where an
uncertainty is made with the default) draws part of every side's load scatter once a draw for the
whole district, the glass's and the walls' alike, and the rest for the side as before. In a band
whose peak scatter is s, the shared part takes (sharedLoadLogSD / s)² of the variance, at most all
of it, and the impulse the same share. Each side's own error keeps its spread, so each side's
chances are the same in expectation; what changes is that the district's totals move together from
one draw to the next. At 0, the default, the code takes the path it always did and the chances are
unchanged to the bit.

**Its size.** No source gives the shared part directly: the load scatter the chances draw is each
fit run's root mean square error held out of the others, "bias and spread together", and the runs'
biases were not recorded apart. The nearest evidence is the held-out runs' median peaks over the
runs' in [the first look's record](surrogate-first-look.md): the streets held out read 1.07, 1.05,
1.04 and 0.98 of their runs by band and the made-up districts held out 1.01, 0.98 and 0.92 (both on
the terms of 25 October 2026, before the outline's), and Beirut's clear-top references 1.04, 1.08
and 1.09 at 0.2, 0.5 and 1.1 kt on the deep-city terms. Their logarithms' root mean square is 0.048
and 0.070, 0.056 together. **0.06** is taken as the evidence's value and **0.12** as a high case,
since the streets' and made-up medians are pooled over several runs and so understate one run's
bias. Against the adopted bands' peak scatter (0.41 within Z 7, 0.19–0.27 beyond), 0.06 is 2–10% of
the variance and 0.12 is 9–40%. A shared bias of known sign (Beirut's over-read at 1–2 km) is a
correction to the fit, not scatter, and is not what this draws.

**Measured** on this box, 100 draws, each scene with its 500 kg charge on 2 m cells. "Glass spread"
is the 10th to 90th percentile of the district's glass draw by draw (each side none 0, some ½,
blown in 1); the reach and walls are the picked mildest and worst; "chances moved" is each side's
chance of being blown in, and each building's of walls damaged, against the same scene at 0, mean
over the district (largest in brackets). For scale, a different random seed at 0 moves them 0.017–0.019
(0.19–0.22) and 0.013–0.024.

| Scene, yield | Shared | Glass spread | Windows break to | Walls damaged | Blown-in chances moved | Walls' chances moved |
|---|---|---|---|---|---|---|
| Square, known | 0 | 466–488 | about 220 m | 86–97 | | |
| | 0.06 | 424–528 | 200–230 m | 80–99 | 0.007 (0.07) | 0.005 |
| | 0.12 | 383–575 | 180–250 m | 72–105 | 0.011 (0.09) | 0.008 |
| Street, known | 0 | 619–641 | 190–200 m | 363–384 | | |
| | 0.06 | 577–686 | 180–200 m | 342–402 | 0.006 (0.07) | 0.010 |
| | 0.12 | 514–745 | 170–230 m | 309–420 | 0.008 (0.10) | 0.015 |
| Square, ×1.5 | 0 | 386–573 | 200–240 m | 70–114 | | |
| | 0.06 | 362–574 | 180–250 m | 70–113 | 0.007 (0.06) | 0.005 |
| | 0.12 | 323–593 | 160–260 m | 66–114 | 0.011 (0.11) | 0.009 |
| Street, ×1.5 | 0 | 526–746 | 170–220 m | 305–448 | | |
| | 0.06 | 507–758 | 170–220 m | 293–445 | 0.006 (0.09) | 0.009 |
| | 0.12 | 464–772 | 150–220 m | 278–450 | 0.008 (0.10) | 0.016 |

- **With the yield known it is most of the spread**: at 0.06 the glass spread is about five times as
  wide (22 to 104 on the square, 22 to 109 on the street), at 0.12 about nine times.
- **With the yield within ×1.5 it adds a little**: 13–14% wider at 0.06, 40–44% at 0.12.
- **The chances hardly move**: a third or less of what a change of seed does, at either size. The
  sides expected blown in over the district move by 0.3% or less with the yield known, and by
  0.5–1.1% at 0.06 and 0.6–1.8% at 0.12 with it uncertain. The walls' expected count falls slightly
  with the size, by 0.4–0.9% at 0.06 and 1.6–2.4% at 0.12 (88.6 against 90.7 buildings on the
  square, yield known), since a building's walls take the worst of its sides and the shared part makes
  its sides' errors more alike.

**Recommendation.** At 0.06 the option does what this stage needs, an honest spread when the
yield is known, for almost no change to the chances; 0.12 widens it further but moves the walls'
expected count by up to 2.4%, on the evidence of pooled medians alone. If adopted, 0.06 is the value to take.
Because the chances' digits change (a different draw), a change of default would land with the
full check, not the bit-identical digests; the live response's networks need no retraining, since
the chances they learned are unchanged in expectation. The default is the user's decision.

### Adopted at 0.06 (25 December 2026)

The user chose to turn it on at 0.06. `Uncertainty.sharedLoadDefault` is 0.06 and every uncertainty
made with the default takes it; `BOMBCAD_SHARED_LOAD_SD=0` turns it off, and another value sets it.
The chances' digits move by the amounts in the table above, so the change lands with the full check
rather than the bit-identical digests. The figures earlier on this page (the square's 200–240 m and
so on) were measured before it, with it off.

## Where it is

- `Sources/BlastModel/OutcomeSpread.swift`: the outcomes, their ranking, colours and words.
- `FacadeLoadSurrogate.Prepared.look(spread:)`, `glassProbabilities(keepDraws:)` (each draw now
  also keeps the share of panes broken and the glass thrown into the rooms) and
  `structureProbabilities(keepDraws:)`.
- `Tests/BlastModelTests/OutcomeSpreadTests.swift`: the chances unchanged, the draws counted back
  to the chances, the picking order and ranks, the yields and colour codes, and the words.
- The explorer: `ExplorerModel.showsSpread`, `ExplorerView`'s "Show other ways it could go", and
  `ExplorerColouring.outcome`.

## Next

- See it on a real screen, and time a full look with and without the draws on the Studio.
- The issue's other half, a generative model of whole outcomes, waits on the learned field
  (emmettl/bombcad-work#33), as the issue says.
