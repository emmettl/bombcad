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
- **Independent draws understate a shared error.** Each side's load error is drawn on its own. A
  real error of the estimate is largely shared at a given distance (the same wave, the same fit), so
  with the yield known the spread of the district's totals shown here is likely too narrow. A
  shared, district-wide load-error draw would widen it, but would also change the chances
  themselves, so it is the user's decision and is not done here.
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
- Decide whether a shared load-error draw belongs in the chances (above).
- The issue's other half, a generative model of whole outcomes, waits on the learned field
  (emmettl/bombcad-work#33), as the issue says.
