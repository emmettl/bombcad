# Roadmap

Where the model is weakest, and what would be done about it. Each model document has its own
detailed list; this one puts them in order across the whole project.

The [long-term vision](long-term-vision.md) describes the broader ambition of exploring
“all explosions great and small”, with detail and physical scope appropriate to each scale.
It is a product direction rather than a delivery commitment. Since 1 November 2026 the immediate
focus is the app that answers live, with the validated solver as its referee
([the plan](#the-plan)).

The [multiple-object scene architecture](multiple-object-scene.md) defines the first scene
requirements and minimum candidate ContinuumKit contracts supporting that vision. It keeps
application ownership, shared extraction and new numerical capabilities as separate steps.
Several deformable structures now share one scene's air and meet through contact, with each
building's results its own; see [contact between bodies](multiple-object-scene.md#implemented-contact-between-bodies).

A separate [RoomCAD and convolution reverb roadmap](https://github.com/emmettl/RoomCAD/blob/main/docs/roomcad-roadmap.md) covers shared SwiftPM
modules, acoustic impulse-response generation, WAV export and potential Driftbox rack
integration, with milestones and acceptance checks. It does not replace the blast-model work
below.

## Standing of the project

BombCAD answers its original question: blast on simple structures can be simulated on a laptop
GPU at tens to a hundred times slower than real time, with physics that is verified against
theory. Against measurements, eleven structural tests give a mixed picture: bending either way
(a slab 4–14% high under its test's load and 12–21% low under a lighter one, a beam's strength
within 2%), impacts on beams with stirrups within a quarter on one mesh but not on a
finer one, shear 11–15% too strong on fine meshes, and full-scale slabs close in and an internal
explosion's roof far too stiff, a quarter to a half of the measured deflection. The defaults were
chosen with these tests in view; of three tests since run blind, two erred on the unsafe side, a
slab never punching and two slabs under a blast collapsing that the model left standing (see the
[independent review](validation-review.md)). It is not validated for engineering decisions, and
nothing in it should be used to judge the safety of a real structure.

## Limitations, most important first

| # | Limitation                                                              | Consequence                                                   | Detail |
|---|-------------------------------------------------------------------------|---------------------------------------------------------------|--------|
| 1 | The structural model has been compared with eleven member tests, and springs back too far | Mostly on the unsafe side, predicting too little damage: shear 11–15% too strong (37% on coarse meshes), the chamber's roof and close-in slabs too stiff (a quarter and a third to a half as far), small charges' slabs 40–70%, struck beams' struts holding where the tests crushed, six elements through 17% strong in bending, bars that slip too stiff nearly everywhere. In detail: on a slab test the peak rises to 124 mm on 32 elements against 109 measured (113 in its repeat), not converged (a strip of it runs away on 32), and under the contest's lower shot reaches about 80% of the peak; a beam bent to failure carries 98–101% of its measured moment; a beam failing in shear carries 111–115% of its measured load on fine meshes, 137% on coarse; beams struck by a falling weight with stirrups peak within 12–24% under light drops and −5% to +3% under heavy ones on 16 elements, and Ando's beams without stirrups peak within 15% on average on 16 elements (53% too far on 24), and A36 breaks at the speed its test did where B36 holds, while Saatci's without stirrups is damaged, and on fine meshes split, by a drop it survived; Peterson's short beams struck to a shear failure (2026) give the forces at a shear span of one depth, the deep ones too stiff, and fail without stirrups, but by splitting along their bars, while those with stirrups that crushed their strut in the test hold; full-scale slabs under close-in charges are left a third to a half as far down as measured, barely spalled and not holed; 2 m slabs with steel in one face or both bend within −20% to +7% under 1.6 kg at 0.5 m but 40–70% as far under smaller charges, and are holed by contact charges at a stable step to a half and a third of the measured size; in a full-scale internal explosion, with the chamber's detailing modelled, the roof's edge peaks at 49 mm against 87 mm in the test paper's own model and is left 25 mm up against 95 mm measured, with cracks that press as they slide, now the confined regime's default (38 and 15 mm without); on the finest mesh the answer has not converged. Bars that slip converge on every mesh but are too stiff nearly everywhere; hourglass control does 7–15% of the work at the slabs' peaks on eight elements through (re-derived on 23 October 2026), where an element's own bending would be under 2%, and the struck beams' agreement leans on it (an element that bends in its cracked concrete without it sends Saatci's heavy drop 20% further), so their standing is low | [Validation](validation.md#an-internal-explosion-in-a-reinforced-concrete-chamber) |
| 2 | Shear failure and joints are the least reliable predictions             | The unsafe side where they err, shear too strong: breach, punching, direct shear and wall–slab joints are indicative only | [Concrete model](concrete-model.md#limitations) |
| 3 | Afterburning's burning time is fitted, and its fireball never cools       | Afterburning and hot air are the default since 15 October 2026 (1.3–2 times slower; off still selectable): incident and suction impulses within a few per cent, rooms within 8%, but the burning time was fitted to the open blast's impulse, and the gas, which since 19 October 2026 loses the heat it radiates, still radiates more than a TNT fireball's 4–7%; turned off, incident impulse is 13–22% low and rooms' gas 48–114% of the design value | [Air-blast model](air-blast-model.md#afterburning) |
| 4 | Peak pressure is under-resolved near the charge                         | Incident peaks close in come within a sixth of Kingery–Bulmash from 1 m/kg^(1/3) for 10–100 kg since the mapped start (18 October 2026; 63–99% for 1 kg), where the balloon left 32–84% (11–47%); reflected peaks near walls still read low, the unsafe side, and need fine or twice-refined air; spall needs cells of 0.005 W^(1/3) and 12 elements through a slab; the comparisons have moved to the mapped start, the long ones on 20 October 2026 with every band kept, but for a few harnesses still on the balloon ([list](validation.md#still-on-the-balloon-start)); charges on terrain get the mapped start since 22 October 2026 ([`aff21dff`](https://github.com/emmettl/bombcad/commit/aff21dff)) | [Validation](validation.md#what-stops-the-spall-and-the-breach) |
| 5 | Collapse compared once, blind, and missed (two of Mendonça's slabs under an open-air charge); debris twice, off slabs under contact charges and brick walls under blasts | Debris held back rather than thrown, the unsafe side for a hazard (as rubble particles, an option, thrown at nearer the measured speed); brick walls crack at the measured heights but fall as one column, shattering on a rigid ground in the open (soft ground, an option, halves that) and thrown half as far as measured in a shock tube; collapse looks plausible, that is all | [Validation](validation.md#slabs-under-contact-charges), [brick walls](validation.md#brick-walls-debris) |
| 6 | Moving solids are a staircase of whole cells                            | Either way, to a cell: wall positions are good to a cell; small fragments are crude. Cut-cell outlines for structures before failure (an option, unrefined air) take the offset out of a wall's impulse but not its peak. A car beside a deformable structure, or on a slope, has its underbody gap taken up to a cell narrower or wider, which can turn whether it overturns (warned, with finer cells offered where they fit) | [Structural model](structural-model.md#coupling-to-the-air) |
| 7 | Up to sixteen bodies of up to eight materials each, bonded within and meeting each other only by contact, lattice-aligned geometry but for planes at one pitch (roof slopes); debris pushed crudely by the air | Real buildings only roughly (IFC buildings import as shells and beams where square to the axes, roof slabs at one pitch if asked, their materials, ties and supports inferred and listed); thrown debris and contact between buildings are approximate | [Structural model](structural-model.md#limitations) |
| 8 | The rebound after a slab's peak is too large; concrete broken under a close-in charge is never removed by default | Too stiff close in, the unsafe side: no hole under a close-in charge, and rebound too large (strength with pressure, and cracks pressed shut, checked: not the cause); removing fragments, an option, holes slabs both ways; rubble kept as particles, an option, holes none | [Validation](validation.md#holes-under-close-in-and-contact-charges) |
| 9 | Supports and freestanding objects are checked against statics and theory, and footings against nine centrifuge events on one sand (FoRCy, FoRDy) | Either way for a footing's rocking moment, settlement within a factor of 1.7, energy a sixth to two thirds of a shaken test's; footings on soil and connections that open and slide are in, as are boxes and cars that slide, lift and overturn; every object takes the air's load, but late flow is not converged and the cars and furniture are illustrative | [Freestanding objects and supports](#freestanding-objects-and-supports) |
| 10 | Only selected panels and document workflows have had visual review      | Other layouts and native interactions may still have problems | Below |

On the last point, see the [native interface review](native-interface-review.md#review-log).

## The plan

Since 1 November 2026 the app comes first: someone new to blast should get a feel for what a
blast does by playing with it. The experience is built from what answers live (surrogates, learned
models and drawing on the GPU), each at about 30 frames a second or more and with its standing
shown. The solver stays the referee and the source of the learned models' training data: a fast
model is judged against it, or against the full estimate, before it becomes a default, and the
default is the user's decision. The numerical models are finished where a live layer needs them,
and otherwise held. Each stage ends with something a user gets, or with a recorded stop. The plan
as it stood item by item before 11 October 2026, with the account of each step, is in the
[roadmap history](roadmap-history.md). This page was last refreshed on 31 December 2026, after
releases 0.7.2 to 0.7.5, 0.8.0, 0.9.0 and 0.10.0 ([0.7.2's notes](release-notes/0.7.2.md),
[0.7.3's](release-notes/0.7.3.md), [0.7.4's](release-notes/0.7.4.md),
[0.7.5's](release-notes/0.7.5.md), [0.8.0's](release-notes/0.8.0.md),
[0.9.0's](release-notes/0.9.0.md), [0.10.0's](release-notes/0.10.0.md)).

### At a glance

*Waits on the user* marks a step that needs the user's decision, hands or data.

**Landed since 0.10.0** (25 December 2026; not yet released)
- **macOS 27:** BombCAD now needs macOS 27, on the user's word of 25 December 2026, and opens and
  saves projects through the document handling macOS 27 brought to SwiftUI
  ([`37ef2a16`](https://github.com/emmettl/bombcad/commit/37ef2a16), [`7c9d3054`](https://github.com/emmettl/bombcad/commit/7c9d3054)); the file format is unchanged. 0.10.0 is the last release for
  macOS 15 and 26.
- **A spread of outcomes** ([other ways it could go](outcome-spread.md)): the explorer's glass and
  walls can show five of the full estimate's own draws, from the mildest to the worst
  ([`bbc1ef38`](https://github.com/emmettl/bombcad/commit/bbc1ef38), [`59a8b8ba`](https://github.com/emmettl/bombcad/commit/59a8b8ba)), and part of the load error is now shared across the district,
  so the spread is not too narrow ([`5119348d`](https://github.com/emmettl/bombcad/commit/5119348d), the user's decision of 25 December 2026).
  Illustrative.
- **A sheeted roof blown off stays off:** a sheet that a lighter blast pulls off its screws is no
  longer kept on by a heavier one ([`8983798b`](https://github.com/emmettl/bombcad/commit/8983798b), the user's decision of 24 December 2026), and
  the live drag's learned response was retrained on the new rule ([`73144a0b`](https://github.com/emmettl/bombcad/commit/73144a0b)).
- **Small charges on coarse cells:** the quick estimate's cell term is taken halfway past the cells
  it was fitted over, reading 0.81–1.08 of converged runs' peaks at 50 and 500 kg where it read
  0.62–0.92 ([`8c01656d`](https://github.com/emmettl/bombcad/commit/8c01656d), [small charges on coarse cells](surrogate-first-look.md#small-charges-on-coarse-cells));
  the estimate now counts the components whose cells lie outside its fit ([`d8c392f4`](https://github.com/emmettl/bombcad/commit/d8c392f4)).
- **The main view's look:** smooth edges, blocks that sit on the ground, horizon haze and shadows
  from the deforming structure ([`0b0269d5`](https://github.com/emmettl/bombcad/commit/0b0269d5), [`779d7959`](https://github.com/emmettl/bombcad/commit/779d7959)).
- **The terrain explosions' crags and scree** ([`809f760c`](https://github.com/emmettl/bombcad/commit/809f760c),
  [stage 3s](hillside-blast.md#stage-3s-crags-without-plates-or-straight-courses-scree-that-sits-in-shade-and-more-cobbles-24-december-2026)).
- **Options, off:** fixed concrete supports that yield, by UFC 3-340-02's bilinear backbone
  ([`f8ad63cb`](https://github.com/emmettl/bombcad/commit/f8ad63cb), [fixed supports that yield](building-envelopes.md#fixed-supports-that-yield)),
  and edges held part of the way ([`eef27c84`](https://github.com/emmettl/bombcad/commit/eef27c84)).

**Landed 2 November to 0.10.0**
- **Protective design you can push around** ([protective design](protective-design.md)): the hazard
  to people from thrown glass, and a barrier wall, film or laminated glass and the stand-off dragged
  on the live model, judged against the full estimate
  ([`1f2e4aff`](https://github.com/emmettl/bombcad/commit/1f2e4aff)). **Best for a Budget** finds
  the walls, glazing and stand-off that leave the fewest people hurt for a given spend
  ([`aa899f79`](https://github.com/emmettl/bombcad/commit/aa899f79),
  [the best protection for a budget](protective-design.md#the-best-protection-for-a-budget-3-november-2026)).
  The drag preview reads each façade in three bands by distance, with the glass networks retrained
  on the user's decision of 8 November 2026
  ([`a53b3d4b`](https://github.com/emmettl/bombcad/commit/a53b3d4b),
  [three façade bands](learned-models.md#three-façade-bands-the-glass-networks-retrained-4-november-2026)).
  Shipped in 0.9.0. Illustrative.
- **The charge from the damage, further:** a district from File ▸ New District keeps its place on
  the map, so a survey in longitudes and latitudes lands on its buildings
  ([`3d41bdca`](https://github.com/emmettl/bombcad/commit/3d41bdca)). Shipped in 0.9.0.
- **The reference corpus by active learning** ([learned models](learned-models.md)): the next runs
  chosen where the networks are least sure, the built-in scenes checked against the networks'
  training range, and what lies outside it left to the CPU's preview
  ([`fd109ae3`](https://github.com/emmettl/bombcad/commit/fd109ae3),
  [`ff8c24af`](https://github.com/emmettl/bombcad/commit/ff8c24af)). Shipped in 0.9.0.
- **Terrain explosions, experimental** ([the quarry face](hillside-blast.md),
  [the ridge cut](ridge-cut.md)): File ▸ New Quarry Face fires a stylised strip of about 117,000
  blocks down a quarry face, played as it is computed
  ([`37457b1f`](https://github.com/emmettl/bombcad/commit/37457b1f)), and File ▸ New Ridge Cut fires
  a notch through a ridge ([`47d105b`](https://github.com/emmettl/bombcad/commit/47d105b)). Rounds
  of look work followed to 14 November 2026
  ([`540ce86b`](https://github.com/emmettl/bombcad/commit/540ce86b)). Shipped in 0.10.0.
  Illustrative: stylised beds, joints and firings for the eye, not a blast-design aid.

**Landed 24 October to 2 November**
- **The explorer, for someone new to blast** ([the explorer](explorer.md)): a new window opens on a
  simpler mode (View ▸ Explore). A charge is put in a made-up town square of 398 buildings
  ([`ca050462`](https://github.com/emmettl/bombcad/commit/ca050462)), a made-up high street of 781,
  or Beirut's port within 1.5 km as a download
  ([`3c38a5a2`](https://github.com/emmettl/bombcad/commit/3c38a5a2)). The wave plays with captions,
  and the glass, the walls, people and fire are told in plain words with how sure each is; one
  change is tried against a pinned picture. Its polish keeps Beirut's drag at 20–22 ms a step and
  colours every chance on a warm scale with a plain legend
  ([`23d7f047`](https://github.com/emmettl/bombcad/commit/23d7f047)). It began as a design note
  ([`6fd9d7e1`](https://github.com/emmettl/bombcad/commit/6fd9d7e1)) and shipped in 0.8.0.
- **The blast wave, live** ([the live wave](live-wave.md)): its front, strength and the shadows
  behind buildings drawn over a district before any run, and dragged with the charge
  ([`ff228494`](https://github.com/emmettl/bombcad/commit/ff228494)). A learned refinement corrects
  its peak, arrival and pulse towards BombCAD's runs
  ([`1ad5a9a2`](https://github.com/emmettl/bombcad/commit/1ad5a9a2)), and has been the default
  within about 1 km of the charge since the user's decision of 2 November 2026
  ([`ebf23558`](https://github.com/emmettl/bombcad/commit/ebf23558),
  [adopted](live-wave.md#adopted-as-the-default-2-november-2026)). Illustrative.
- **The live drag and instant what-ifs**
  ([learned models](learned-models.md#the-live-drags-learned-response-1-november-2026)): a learned
  response on the GPU judges the drag preview in 20–25 ms a Beirut frame, where the CPU took
  0.6–0.8 s, and agrees with the full estimate as closely
  ([`b01c1d40`](https://github.com/emmettl/bombcad/commit/b01c1d40)); it has been the default since
  the user's decision of 1 November 2026
  ([`da1e750b`](https://github.com/emmettl/bombcad/commit/da1e750b)). The charge's size and every
  building's glass, walls and roof re-colour the city as a control moves
  ([`87de5211`](https://github.com/emmettl/bombcad/commit/87de5211),
  [instant what-ifs](learned-models.md#instant-what-ifs-2-november-2026)). Retrained on small
  scenes on 2 m cells, it colours the explorer's square and street as closely as the CPU's preview
  or more ([`d653a88e`](https://github.com/emmettl/bombcad/commit/d653a88e),
  [small cells](learned-models.md#small-cells-and-close-charges-2-november-2026)).
- **Fire after the blast** ([fire after the blast](fire-spread.md)): each building's chance of
  catching from its neighbours over the hours after a blast, headless
  ([`d9681364`](https://github.com/emmettl/bombcad/commit/d9681364)) and as a layer in the app
  ([`b24fa41c`](https://github.com/emmettl/bombcad/commit/b24fa41c)). Its fast path keeps the
  district between layers, so a frame of its wind sliders takes 8 ms on Beirut, from 45
  ([`0032d946`](https://github.com/emmettl/bombcad/commit/0032d946),
  [a fast path](fire-spread.md#a-fast-path-for-the-preview-2-november-2026)). Illustrative.
- **The charge read back from the damage** ([charge inference](charge-inference.md)): a network
  weighs each mark of glass or walls in under a millisecond, as well as the full reckoning on the
  same chances ([`fc8d73c7`](https://github.com/emmettl/bombcad/commit/fc8d73c7)). In the app,
  Simulation ▸ Read the Charge from the Damage… paints the chance of the charge's place on the
  ground as the user marks buildings; on a made-up district it never saw, 30 marks put the charge
  88 m off and its yield within a factor 1.9 (median)
  ([`b71d9ec6`](https://github.com/emmettl/bombcad/commit/b71d9ec6),
  [marking the damage](charge-inference.md#marking-the-damage-in-the-app-2-november-2026)).
- **The iPad viewer and replay pacing** ([the spatial viewer](spatial-viewer.md)): built, signed and
  measured on the user's iPad Pro, where it draws a view in 11–12 ms with under a tenth of its
  memory ([`7244965a`](https://github.com/emmettl/bombcad/commit/7244965a),
  [measured](spatial-viewer.md#on-the-ipad-pro-measured-2-november-2026)). Replays, on the iPad and
  on the Mac, now play at the pace of the run's own time on the display's refreshes
  ([`bacf3604`](https://github.com/emmettl/bombcad/commit/bacf3604)). The iPad mini is not yet
  measured.
- **In 0.7.2 to 0.7.5:** a run on a Mac nearby draws what a run here draws
  ([`c8c7157e`](https://github.com/emmettl/bombcad/commit/c8c7157e)); the quick estimate's façades
  refitted on runs whose top clears the hills
  ([`775d0426`](https://github.com/emmettl/bombcad/commit/775d0426)), with far terms past 2 km of
  city ([`ee7ca954`](https://github.com/emmettl/bombcad/commit/ee7ca954)) and facing as their map
  outlines, so it no longer depends on how the city lies on the grid
  ([`940ba3b2`](https://github.com/emmettl/bombcad/commit/940ba3b2),
  [adopted](surrogate-first-look.md#façade-incidence-from-map-outlines-28-october-2026)); the
  protection planner's margin for the scatter between sides
  ([`fc1f26f4`](https://github.com/emmettl/bombcad/commit/fc1f26f4)); stone walls' chances
  calibrated ([`cf885575`](https://github.com/emmettl/bombcad/commit/cf885575)); structures on
  their own 7–8% faster, on the user's decision to let results move at the rounding level
  ([`bb11edf5`](https://github.com/emmettl/bombcad/commit/bb11edf5)); every control named for
  VoiceOver and the 3D view moved from the keyboard
  ([`13072f65`](https://github.com/emmettl/bombcad/commit/13072f65)); corrupt GeoTIFF and IFC files
  refused with a message ([`b6e019b1`](https://github.com/emmettl/bombcad/commit/b6e019b1)). The
  hybrid far field's over-read beyond 1.5 km was the reference run's low top, not the surrogate
  ([`44936c46`](https://github.com/emmettl/bombcad/commit/44936c46),
  [the full run's top](hybrid-far-field.md#the-full-runs-top-drains-its-far-loads-25-october-2026)).

**Now**
- **The next release**, with the above, is being prepared on the Studio; the app's own save dialog
  is tried by hand before it is cut.
- **The terrain explosions until they look strong.** On the user's word of 23 December 2026 the
  look work carries on through what the last rounds left
  ([stage 3s, second pass](hillside-blast.md#stage-3s-second-pass-the-crags-top-and-its-beds-lines-24-december-2026)).
  Every frame since stage 3 was made offscreen or written on Linux: the user's look in the app
  comes next, and the ridge crest's bedding lines *wait on the user*.
- **Concrete walls' stiffness:** whether fixed supports that yield become the default *waits on
  the user*. It brings walls past 0.1° from 0.49 to 0.60 of the detailed model's rotation (median),
  and the live drag's learned response would need retraining.
- **The thin client: view on a laptop, solve on the Studio** ([what is
  drawn](distributed-computing.md#what-is-drawn-over-the-scene-24-october-2026)). The run on the
  MacBook *waits on the user*.

**Next**
- **One sitting with the devices** *waits on the user*: the iPad as a live estimator on its own
  (the benchmark is built and waits for the device run), the iPad viewer's run over real Wi-Fi,
  the MacBook run above, VoiceOver on a real screen
  ([its checklist](native-interface-review.md#voiceover-on-a-real-screen)), and the spread of
  outcomes seen on a real screen.
- **Checks shared across several Macs:** built on a branch, not yet tried with a second Mac.
- **Slow app suites in a full check:** find why some wait 450–615 s behind others; they have a
  30-minute limit for now ([`f1e31ba1`](https://github.com/emmettl/bombcad/commit/f1e31ba1)).
- **The learned field model** ([learned models](learned-models.md#field-model-2-in-the-app-23-october-2026)):
  field model 2, an option, off, gives the peak at every storey's façades
  ([`038da0a3`](https://github.com/emmettl/bombcad/commit/038da0a3)). Whether it becomes the
  default *waits on the user*. Training on the PCs carries on as the learned models' common ground,
  and a generative model of whole outcomes waits on it.

**Later**
- **Whole-event simulation** ([whole-event simulation](whole-event.md)): the large-panel block's
  collapse is quoted as a range ([`0dfb4f57`](https://github.com/emmettl/bombcad/commit/0dfb4f57)),
  on a ground with friction ([`bf8b15bc`](https://github.com/emmettl/bombcad/commit/bf8b15bc)) and
  in live air ([`b48386cd`](https://github.com/emmettl/bombcad/commit/b48386cd)); its debris comes
  to rest with its displacements kept precisely
  ([`24d87c28`](https://github.com/emmettl/bombcad/commit/24d87c28)), and it carries its dust
  ([`8676ecea`](https://github.com/emmettl/bombcad/commit/8676ecea)). The collapse stays
  illustrative and is not offered in the app; the dust's second stage waits until it can be done
  cheaply.
- The fireball's radiation (*the user chooses the route*, or leaves it paused); cladding torn off
  a purlin that deforms (stopped for the test rig's dimensions); soil with a fast elastic front; the
  ground-shock half-space in three dimensions; charges of other shapes than a sphere, for a crater
  coupled to the blast.
- A steel column's web breached close in and its frame under a blast, against their tests' paper
  ([`c2b7c28f`](https://github.com/emmettl/bombcad/commit/c2b7c28f),
  [`9b099071`](https://github.com/emmettl/bombcad/commit/9b099071)): recorded and stopped, with
  fillets in the shells' junction proposed.
- People in the scene's next stage, injuries by place, once AZF's zone tables or Oklahoma City's
  block can judge it ([future work](people-in-the-scene.md#future-work)).
- The CUDA follow-ups, parked at their cap ([below](#distributed-computing)).
- Sources to obtain for validation: *the user obtains them* ([data wanted](data-wanted.md)).

**Big bets**, apart, each with a cheap first step: [below](#big-bets). Since 1 November one more
is among them: whether a building stands, learned by a network over its members.

### Validation

More evidence is worth more than more features.

- **Done:** eleven member tests and the air's references compared ([validation](validation.md#summary));
  an [independent review](validation-review.md) of the record; the model's spread over uncertain
  inputs ([ensembles](validation.md#the-models-spread-from-uncertain-inputs)); the reference curves'
  own scatter ([data survey 3g](data-survey.md#3g-the-reference-curves-own-scatter)); each result's
  [standing and error bands](standing.md), direction first; a
  [mesh-refinement study](validation.md#convergence-on-todays-defaults): nothing converges with the
  measurement inside the change, and failures flip with mesh and step.
- **Done:** blind test 1, Hrynyk's slabs struck by a falling weight, scored *between*; tests 2 and
  3, Mendonça's slabs under an open-air charge and Reynolds's high-strength slabs, scored *worse*
  ([validation](validation.md#blind-test-1-hrynyks-slabs-struck-by-a-falling-weight)).
- **Done:** collapse a result of its own, illustrative until a compared collapse of that
  structural system agrees ([standing](standing.md#collapse)).
- **Done, 20 October:** the long comparisons off the balloon start: Beirut and the districts,
  terrain, the landscape, ground motion, Dial Pack and the panel block, every band kept
  ([record](validation.md#off-the-balloon-on-20-october)).
- **Done, 21–22 October:** broken panes against Sandia's 1998 filmed windows, flying at 0.81–1.03
  of the four measured speeds ([`5554408b`](https://github.com/emmettl/bombcad/commit/5554408b));
  craters against H. F. Cooper's 1976 data, surface bursts 1.01 of the radius
  ([`d9246f12`](https://github.com/emmettl/bombcad/commit/d9246f12)); the concrete walls' chances
  re-judged on 2 m references, and again after the terrain start's fix, the same
  ([`87ea4c9c`](https://github.com/emmettl/bombcad/commit/87ea4c9c),
  [`14707293`](https://github.com/emmettl/bombcad/commit/14707293)). Three sources the user obtained
  are placed ([`b3f2e274`](https://github.com/emmettl/bombcad/commit/b3f2e274)), and the search
  for loads measured at height on façades and roofs is in data wanted
  ([`0a70571f`](https://github.com/emmettl/bombcad/commit/0a70571f)).
- **Waits on the user:** the sources marked *needs the user to obtain* in
  [data wanted](data-wanted.md), chiefly ACI SP-306 for the high-strength slabs, Saatci's
  records, Kasun-III's mapped debris, shear across cracks at high rates, a footing under fast
  loading, and the references behind Kingery–Bulmash's and UFC 3-340-02's scatter.

### Concrete

Strategy and decisions: [concrete strategy](concrete-strategy.md).

- **Done:** options no case supports retired; defaults chosen by regime
  ([selecting by regime](concrete-strategy.md#selecting-by-regime-instead-of-waiting-for-agreement));
  stages 0–3 of the [staged plan](concrete-strategy.md#4-a-staged-plan), the last (failed concrete
  as rubble particles) an option for debris ([rubble](validation.md#rubble-kept-as-particles-stage-3));
  hourglass control traced ([validation](validation.md#hourglass-control)), and its share
  re-derived on 23 October with each step's work counted at the mean of its stresses, a little
  lower at the slabs' peaks ([`e0d9c631`](https://github.com/emmettl/bombcad/commit/e0d9c631)).
- **Done, 22–24 October, past failure** ([whole-event simulation](whole-event.md#what-gave-out-first)):
  elements crushed or sheared past the step's reach are removed rather than ringing, compaction
  counts from the shape an element had when pressed, rubble crushes rather than springs, and broken
  bars take their steel with their rubble. Elements that never get that far are unchanged.
- **Stopped, 20 October:** an element that bends in its cracked concrete without hourglass control
  (`assumedStrainCracking`, an option, off). It is sound in dynamics, but struck beams go 20%
  further than their tests and a slab loses three to four times the elements. What it showed lowered the
  struck beams' standing to low ([`19ae1630`](https://github.com/emmettl/bombcad/commit/19ae1630)).
  The next attack on limitation 1 is cracked concrete's stiffness and shear, not the element; it is
  not yet taken up.
- **Stopped, for data:** Peterson's short beams under impact
  ([Peterson](validation.md#short-beams-struck-to-a-shear-failure)): the crack angles are right, the
  failures wrong, and strut tests that could say why are in [data wanted](data-wanted.md).
- **In reserve:** stage 4, a peridynamic zone, only if stage 3 cannot hole the right slabs.
- **Deferred:** embedded strong discontinuities (E-FEM), tried three times and not adopted
  ([alternatives](concrete-strategy.md#3-alternatives-for-the-failure-zones-only)).
- **Blocked:** the tensile strain-rate law at 1 to 10 per second needs tests that separate the
  material from the specimen's inertia; fragment sizes need Kasun-III's debris.

### Air

- **Done:** afterburning, hot air and dissociation; refinement in one or two levels; gravity and
  sub-grid mixing as options ([air-blast model](air-blast-model.md)); radiative cooling
  ([thermal radiation](thermal-radiation.md#against-clough-and-clubleys-41-kg-fireball)); terrain
  on cut cells ([terrain](terrain.md#cut-cells)); bursts checked to 40 m/kg^(1/3)
  ([large scenes](large-scenes.md)); the mapped one-dimensional start for each charge, under the
  comparisons since 20 October ([a finely resolved start](air-blast-model.md#a-finely-resolved-start)).
- **Done, 20–21 October:** refinement's fixed cost among many blocks cut (a corridor's GPU time
  2.71 to 2.02 s, [`3c57b09b`](https://github.com/emmettl/bombcad/commit/3c57b09b)); walls at
  400–600 m of 0.5 kt against finer air: 4 m cells read their peaks 13–19% low, 2 m corridors
  are converged against 1 m
  ([walls against finer air](surrogate-first-look.md#walls-at-400600-m-against-finer-air-21-october-2026)).
- **Done, 22 October:** a charge on terrain gets the mapped start, the ground under it a mirror
  along its own slope; it had always started as the balloon. On Beirut's terrain the impulse rises
  about 9% on 4 m cells and is the same at every refinement within 2%, where 1 m read 14–17% low
  ([`aff21dff`](https://github.com/emmettl/bombcad/commit/aff21dff)).
- **Next:** reflected peaks near walls; charges of other shapes than a sphere, a disc or a
  cylinder, which a crater coupled to the blast needs first (*the user's decision*,
  [effects beside the blast](#effects-beside-the-blast)); the products as a second gas only for contact charges
  (their own equation of state in the mapped start moved open-air loads too little,
  [record](validation.md#the-products-own-equation-of-state-18-october)).
- **Deferred:** cut cells for moving solids.

### Structures and supports

- **Done:** shells and beams with solids in one body; several materials, masonry as units and
  joints, steel, glass and timber; up to sixteen bodies meeting by contact
  ([multiple-object scene](multiple-object-scene.md#implemented-contact-between-bodies)); base
  connections, steel connections, joints at any angle, precast seats, and footings on soil and on
  a slope ([supports](structural-model.md#supports-and-connections-as-they-were-built),
  [footings on a slope](validation.md#footings-on-a-slope)); the cap on cut slivers under
  structures on refined levels ([terrain](terrain.md#cut-cells)).
- **Done, 23 October, speed:** the structure step 12% faster on a body alone, the same to the bit
  ([`da4cf57d`](https://github.com/emmettl/bombcad/commit/da4cf57d)); most of what it lost since
  3 October is the presence of rarely taken paths, not their work
  ([structure step cost](performance.md#structure-step-cost)). Splitting the element pass in two,
  or compiling it for the air's gas, moved results and was not landed
  ([`1cfc70a9`](https://github.com/emmettl/bombcad/commit/1cfc70a9)).
- **Waits on the user:** specialised element kernels, up to 44% faster, which move results at the
  rounding level and would land with the full check.
- **Done, approximation:** [profiled steel sheeting](profiled-sheeting.md), its flanges buckling
  and keeping their folds, screwed by screws that pull through; every envelope component judged on
  its [equivalent uniform load](building-envelopes.md#envelope-components-and-their-pressure-histories);
  unreinforced masonry arching between returns, an option, off
  ([arching](building-envelopes.md#arching-between-returns)).
- **Traced to an end:** the rebound after a slab's peak, set by the mid-span hinge turning back
  about its bars ([concrete model](concrete-model.md#how-the-model-got-here), step 16).
- **Stopped, for data:** dowelled seats and CLT's screwed angle connections; a shaken footing's
  lurch and the rest of its energy, which want the sand as a continuum
  ([validation](validation.md#a-footing-shaken-on-dry-sand)); cladding torn off a purlin that
  deforms, its ADBLAST reference prepared
  ([`5b4b4fc8`](https://github.com/emmettl/bombcad/commit/5b4b4fc8)) but the blast rig's layout
  and support spacing not given.
- **Next, for sheeting** ([what is left](profiled-sheeting.md#what-is-left-scoped)): buckled shapes
  snapping through after the blast; buckling earlier than plate theory says.
- **Blocked:** a footing or connection under fast loading ([data survey 3b](data-survey.md#3b-a-footing-or-connection-under-fast-loading)).

### Freestanding objects and supports

Supports are under [structures and supports](#structures-and-supports) above.

- **Done:** boxes, a simplified car and populated scenes
  ([staged plan](freestanding-objects.md#the-staged-plan)); objects and a deformable structure in
  the air together, striking it at its own step. A car beside a structure whose underbody gap the
  cells take up is warned of, with finer cells offered.
- **Deferred:** a fractional shell boundary to converge the late flow, and the objects' finer
  patches beside a structure ([limitations and future work](freestanding-objects.md#limitations-and-future-work)).
- **Blocked:** no blast test of a vehicle or furniture is known; the cars stay illustrative.

### Effects beside the blast

One way and separable ([distributed computing](distributed-computing.md#the-long-term-visions-effects)).

- **Done, an approximation:** [fragments](fragments.md) and their [hazard](fragments.md#hazard);
  [blast hazards](hazards.md), K-factor distances and injury from the run's own peaks, and debris
  from failed envelope components ([hazards](hazards.md#debris-from-failed-envelope-components));
  [an empirical crater](cratering.md) by Cooper's scaling, five of six measured craters within a
  third. Since 22 October a raised charge's height is measured to its centre and glacial soil
  takes Cooper's wet-soil law (*the user's decision*,
  [`ec7c5dde`](https://github.com/emmettl/bombcad/commit/ec7c5dde)), and the crater grows over its
  formation time in the replay and the USD, carried past the run's end
  ([how it grows](cratering.md#how-it-grows),
  [`86f4433d`](https://github.com/emmettl/bombcad/commit/86f4433d),
  [`744b5236`](https://github.com/emmettl/bombcad/commit/744b5236)).
- **Done, illustrative and relative:** [people in the scene](people-in-the-scene.md), in the app
  since 0.7.0: occupants by use and time of day, and the share hurt by building and by band, with
  changes against a pinned baseline
  ([`efad4966`](https://github.com/emmettl/bombcad/commit/efad4966),
  [`54ccb006`](https://github.com/emmettl/bombcad/commit/54ccb006)). The counts read 4–12 times
  Beirut's record, so they sit behind Show counts with a warning; the next stage, injuries by
  place, needs AZF's zone tables or Oklahoma City's block to judge it.
- **Done, illustrative:** the fireball's [thermal radiation](thermal-radiation.md) and
  [surface heating](surface-heating.md); [ground shock](ground-shock.md) as the manuals' estimate,
  a layered soil column or an elastic half-space; [gas deflagrations](deflagration.md), FM Global's
  vented tests within 0.4–1.6.
- **Done, 20 October:** the cloud's top in Church's measured air stays with his tops to five
  minutes, 0.88–0.98 of them from three minutes on
  ([fireball rise](fireball-rise.md#in-churchs-own-air-20-october-2026)); ground points labelled
  where the ground's wave outruns the blast, which finds Prairie Flat's outrunning limit, and the
  half-space carries the motion ahead of it within a factor of two
  ([Prairie Flat](ground-shock.md#against-prairie-flat)).
- **Stopped, 20 October:** the deflagration's flame stalling when lit in the middle (0.4–0.6 of the
  tests), traced to the vent drawing unburnt gas from the back front faster than it burns
  ([the stall](deflagration.md#the-centre-lit-stall-traced-20-october-2026)); nothing adopted.
- **Paused, the user's choice:** the fireball's radiation, about 21% radiated against Dial Pack's
  5.1%. Mixing-limited afterburning was tried and stopped
  ([an option](thermal-radiation.md#mixing-limited-afterburning-20-october-2026)); what remains is a
  turbulence measure that holds at the fireball's edge, or flame sheets per cell.
- **Stopped, 22 October, at its first rung:** a crater coupled to the blast near the charge.
  Against Clarke's plate over a charge in free air and on sand, BombCAD's air gives the impulse of
  the sphere it models, but the tests' discs put their flat face toward the plate, about 2.7 times
  that at its centre, so the impulse to 100 mm reads 0.56–0.65 before any soil
  ([the stop](cratering.md#the-first-rung-and-the-stop-22-october-2026),
  [`5d0a04bc`](https://github.com/emmettl/bombcad/commit/5d0a04bc)). Charges of other shapes come
  first, then the rung again, then the soil: *the user's decision*.
- **Later:** soil with a fast elastic front ahead of its crushing, to give Prairie
  Flat's arrivals and peaks together; the half-space in three dimensions on the GPU.
- **Blocked:** measurements wanted in [data wanted](data-wanted.md) 3a (ground shock), 3d (a
  cloud's growth), 3e (fireball radiation) and 3f (a vented deflagration).

### Scale and import

- **Done:** [large scenes](large-scenes.md) of hundreds of tonnes to kilotonnes; exposure-only
  [building envelopes](building-envelopes.md) from IFC, mesh and floor-plan imports and
  OpenStreetMap footprints, with a [one-way damage model](building-envelopes.md#one-way-damage-single-degree-of-freedom);
  a cost-against-fidelity advisor ([choosing settings](performance.md#choosing-settings)); the
  [large-panel flats](large-panel-flats.md) and the [process plant](process-plant-explosion.md).
- **Built, building types** ([what each needs](new-materials.md#what-each-building-type-needs)):
  - UK terraced houses ([the terraced houses](shell-model.md#the-terraced-houses)). Since
    21 October the sample is the pre-1919 solid one-brick row, within a category of the wartime
    surveys at every distance by 0.3 s, its fronts standing by arching
    ([validation](validation.md#solid-one-brick-walls-20-october-2026)); the 1930s cavity row, a
    second sample, still grades one or two categories too severe beyond 11 m.
  - Steel portal-frame warehouses with profiled cladding
    ([warehouse](profiled-sheeting.md#the-portal-frame-warehouse-sample)).
  - Transport hubs with long-span steel and glass roofs ([transport hub](transport-hub.md)),
    laminated glass and buckling checked; a dynamic buckling test is still wanted.
- **Done, 21 October:** importers that refuse corrupt DXF, SVG, ESRI grid, BigTIFF and OSM files
  rather than trap, hang or misread them, found by fuzzing
  ([`8fe66416`](https://github.com/emmettl/bombcad/commit/8fe66416),
  [`5b94640b`](https://github.com/emmettl/bombcad/commit/5b94640b)). **Later:** the readers not
  yet fuzzed.

### Distributed computing

- **Done:** sweeps and ensembles shared across Macs by measured speed; the effects beside the
  blast placed on other Macs by cost
  ([several consumers](distributed-computing.md#several-consumers-on-several-machines)); Macs
  nearby as workers without SSH ([Macs nearby](distributed-computing.md#macs-nearby-without-ssh)).
- **Done, 20–21 October, Linux:** the CPU-only models in a module of their own that builds on Linux,
  `blastmodel` to run their studies there, CPU sweeps sent to a Linux PC, and a Linux lane in the
  pre-push check ([on Linux](linux.md),
  [`781c6204`](https://github.com/emmettl/bombcad/commit/781c6204)), its shared copy protected from
  concurrent senders ([`34c28008`](https://github.com/emmettl/bombcad/commit/34c28008)). The PCs
  also train the learned models ([learned models](learned-models.md)). Since 23 October their
  datasets and jobs are kept in bounds, a send that would fill a disk is refused
  ([`0dfb744e`](https://github.com/emmettl/bombcad/commit/0dfb744e)), and a PC that answers but
  cannot write its staging folder leaves its suites to the Mac
  ([`c32bb079`](https://github.com/emmettl/bombcad/commit/c32bb079)).
- **Done, 21–24 October, the thin client:** a run sent to a Mac nearby and watched here
  ([`8c85f016`](https://github.com/emmettl/bombcad/commit/8c85f016)); its frames on a socket of
  their own sealed with the pairing's keys, 40–45 MB/s over Wi-Fi where the network framework
  carried 4–7, which also settles the mini's slow sending; pause, resume and rerun with edits
  ([`fb237073`](https://github.com/emmettl/bombcad/commit/fb237073)); and what the view draws over
  the scene carried in each frame and kept in the recording
  ([`c8c7157e`](https://github.com/emmettl/bombcad/commit/c8c7157e),
  [what is drawn](distributed-computing.md#what-is-drawn-over-the-scene-24-october-2026)).
- **Waits on the user:** the thin client on the MacBook, against a signed build sharing the
  Studio's GPU; a direct Tailscale path to the PC, whose link has gone through a relay at about
  0.25 MB/s since 23 October, so that training moved to the Studio.
- **A portable compute backend (a big bet), Codex's CUDA work** ([CUDA backend](cuda-backend.md),
  [heterogeneous compute](heterogeneous-compute.md)):
  - **Done:** a CUDA worker, derived from the production kernels, that generates training targets
    for uniform and static-terrain air on the NVIDIA PC
    ([`0181b978`](https://github.com/emmettl/bombcad/commit/0181b978)), each case checked against
    its Metal reference before it is accepted
    ([`64df301c`](https://github.com/emmettl/bombcad/commit/64df301c)). A flat full-size case
    passes.
  - **Capped and parked, 22 October:** after the terrain start's fix the flat and sloping cases
    pass, and Beirut misses one first-phase impulse, its phase closed early on a single sample a
    hundredth of a pascal below zero. The studies of the clock, the pressure readers and the
    weak-wave arithmetic behind it located the sensitivity but found no fix that keeps the
    references, and the user's cap of three more experiments was reached
    ([closeout](../Benchmarks/CUDAAcceptance/2026-10-22-capped-closeout/summary.md),
    [`23616463`](https://github.com/emmettl/bombcad/commit/23616463)). Bulk CUDA data stays gated,
    no tolerance has been relaxed to admit it, and the follow-ups are parked; Codex has returned
    to Edgerton.
  - **Measured:** a queue that sends each field job to Metal or CUDA by cost took 12.5% less time
    on eight full-size replays of one case ([`55b4ed89`](https://github.com/emmettl/bombcad/commit/55b4ed89));
    the thermal model on the PC is deferred, since sending its inputs costs more than computing
    them on the Mac ([`e38b75cb`](https://github.com/emmettl/bombcad/commit/e38b75cb)); the
    worker's costs profiled and the PC's clock audited before timings are compared
    ([`25736353`](https://github.com/emmettl/bombcad/commit/25736353)).
  - **Not yet:** refinement, structures or the app on CUDA. The subset is air for training data,
    not a full backend.

### Usability, in parallel

- **Done:** each result's [standing and error bands](standing.md); export as USD and OpenVDB
  ([USD export](usd-export.md)); saved runs and comparison ([run comparison](run-comparison.md));
  the offscreen and real-screen reviews' fixes
  ([review log](native-interface-review.md#review-log)); materials that look like what they are.
- **Done, in 0.6.0 and since:** replay a run and scrub through it, and continue from any saved
  state, the same to the bit ([replaying a run](using-the-app.md#replaying-a-run),
  [checkpoints](checkpoints.md)). Since 0.6.0 the replay keeps vents, envelope damage, the thermal
  paint and the cloud as they change, and recording costs the main thread under a millisecond a
  frame ([`48a8d354`](https://github.com/emmettl/bombcad/commit/48a8d354)). Settled structures are
  kept between runs, and a run's envelope judgement is 2.3 times faster
  ([`b8cd063c`](https://github.com/emmettl/bombcad/commit/b8cd063c)).
- **Done, in 0.7.0 and 0.7.1:** drag the charge and the quick estimate follows it, with the hazard
  rings and stand-off lines ([dragging the charge](surrogate-first-look.md#dragging-the-charge-20-october-2026));
  a look at the panels new since 0.6.0, and the faults it showed fixed
  ([since 0.6.0](native-interface-review.md#since-060-23-october-2026),
  [`f2754b91`](https://github.com/emmettl/bombcad/commit/f2754b91)); a first iPad viewer, from the
  source, that replays a Mac's kept runs ([the spatial viewer](spatial-viewer.md)).
- **Done, 2 November 2026:** the iPad viewer measured on the iPad Pro, and replays paced by the
  run's own time ([measured](spatial-viewer.md#on-the-ipad-pro-measured-2-november-2026)). The
  iPad mini is still to be measured.
- **Next, waits on the user:** Full Keyboard Access and VoiceOver on a real screen
  ([remaining checks](native-interface-review.md#remaining-checks)).

## Horizons

Longer aims, set on 18 October 2026. The binding limit is how long a run takes on one Mac, so
most are about reaching an answer for less, with the full solver kept as the referee. Each has its
first step done:

1. **Refinement steered by the decision.** A corridor from the charge gives one building full
   refinement's answer at a fraction of its cost; refining toward chosen buildings is in the app
   ([refinement steering](refinement-steering.md)). Since 21 October the quick estimate's close
   calls, buildings with a chance between 0.2 and 0.8, are run in the air within a budget: on
   Beirut the first answer in 13 s, eight in 22 s
   ([close calls](surrogate-first-look.md#close-calls-refined-by-the-solver-21-october-2026)).
2. **Answers in seconds.** The façade surrogate gives a district's glass in half a minute
   ([first look](surrogate-first-look.md)); since 20 October roofs take their own terms and walls
   are judged on loads saved without the old 65.5 kPa cap
   ([walls and roofs](surrogate-first-look.md#walls-and-roofs-20-october-2026)), and streets and
   close-in façades are loaded as fine runs load them. Since 23 October its façade terms are
   refitted on runs refined to 2 m with the terrain start's fix, and lower behind buildings close
   to a charge among them, 1.2 times the runs' peaks there where they read 1.7; concrete walls take
   ×1.15 in place of ×1.3 ([adopted](surrogate-first-look.md#adopted-23-october-2026),
   [`327497ee`](https://github.com/emmettl/bombcad/commit/327497ee)). A refit of the peak terms on
   the full-length boxes did worse on the glass chances and the hybrid, and was not adopted
   ([`372457e9`](https://github.com/emmettl/bombcad/commit/372457e9)). The learned field model is
   the next step: field model 2 gives the peak at every storey, its glass well ahead of the
   surrogate's and field model 1's on Beirut's 2 m near boxes, a city it never saw
   ([the near boxes](learned-models.md#the-near-boxes-run-to-their-corners-23-october-2026)).
   Whether it becomes the default *is the user's decision*
   ([the decision](learned-models.md#the-decision-for-the-user)).
3. **City scale in minutes.** File ▸ New District runs the air to a hand-over radius and the
   surrogate beyond it: Beirut at 0.5 kt in about 7 minutes against 34, its glass within 0.04
   ([a city in minutes](hybrid-far-field.md)). Channelling down streets matters at tonne-scale
   yields (1.2–2 times the peak) but not at the far field's, so it went into the surrogate, not a
   far-field term. On the refitted surrogate the share of sides broken at 0.2 kt beyond 1.5 km
   comes within 0.06 of the full run's, but at 1.1 kt the peaks there read 1.12–1.19 times the
   full run's, on the safe side
   ([on the refitted surrogate](hybrid-far-field.md#on-the-refitted-surrogate-23-october-2026)).
4. **Uncertainty by default.** Each building side's chance of broken, blown-out and thrown glass
   ([glass by chance](glass-probability.md)), and since 20 October its walls' and roof's
   ([walls and roofs](glass-probability.md#walls-and-roofs)): concrete walls calibrated on 2 m
   references, roofs a little low in the middle, masonry high, and failure not given a chance. The same scene gives the
   same chances every time.
5. **From damage back to the explosion.** Yield and place inferred from arrival times, in the app
   ([charge inference](charge-inference.md)). Through the quick estimate, Beirut's surveyed stone
   buildings agree with the arrivals, its concrete ones do not
   ([surveyed damage](charge-inference.md#beiruts-surveyed-damage-20-october-2026)).
6. **Protective design.** The cheapest glazing, film, stand-off and barrier changes that meet a
   glass hazard target, in the app since 0.6.0 ([protective design](protective-design.md)). Fine
   runs behind buildings and barriers gave the surrogate its close-in branch and street gains; a
   shielding factor for barriers was not adopted, so barriers still barely change the estimate,
   on the safe side
   ([fine runs](protective-design.md#shielding-barriers-streets-and-close-in-loads-on-fine-cells-20-october-2026)).

Under all of them is raw speed: everything kept on the GPU, compact storage for coarse levels,
smarter steps, and work spread across machines ([distributed computing](#distributed-computing)).

## Big bets

Apart from the main line, each with a cheap first step and a stated way to fail:

- **Calibrate the whole model against the whole record at once.** Three parameters against 21
  comparisons ([`f91024bc`](https://github.com/emmettl/bombcad/commit/f91024bc)), then a fourth,
  the concrete's fracture energy, with Wu's and Chiquito's slabs
  ([step 2](calibration.md#step-2-fracture-energy-and-slabs-that-read-the-air-and-the-concrete-22-october-2026),
  [`8c6df5ec`](https://github.com/emmettl/bombcad/commit/8c6df5ec)): today's values lie inside
  every posterior, the fracture energy is not learnt, and the record narrows nothing further, so
  no default changed. What would narrow it is ranked in [data wanted](data-wanted.md).
- **BombCAD's validation as an open benchmark** others can run and be scored on
  ([open benchmark](open-benchmark.md)): ten cases and a scorer, two of them with reproducible
  input decks and history readers ([`a163e9f9`](https://github.com/emmettl/bombcad/commit/a163e9f9)).
  Two other codes have run those two decks: pyro2 to the decks' contract
  ([`99fc0fca`](https://github.com/emmettl/bombcad/commit/99fc0fca)) and Clawpack 5.14.0
  ([a third code](open-benchmark.md#a-third-code-clawpack-22-october-2026),
  [`10d22df5`](https://github.com/emmettl/bombcad/commit/10d22df5)), each scoring 0.96 on the free
  field and 0.60 on the room, where BombCAD's 0.5 m control scores 0.50 on the free field. Next,
  the gaps the contract leaves, such as a rule for a mesh that departs from the deck's.
- **Run the solver on other GPUs: a portable compute backend.** The CUDA work under
  [distributed computing](#distributed-computing) was its first step; it is parked at the user's
  cap, and nothing in the product waits on it.
- **Whole-event simulation:** blast, collapse, debris and dust in one run. Taken up, and now in
  Later: a collapse carried to 10 s, quoted as a range, its debris at rest and its dust carried
  ([whole-event simulation](whole-event.md)). Collapse stays unearned until limitation 1 improves,
  since hourglass control, not the concrete, does most of the work of the hinges the floors fold
  along.
- **Blasts near and under water**, for ports, quays and ships. First, a one-dimensional underwater
  burst against Cole's similitude.
- **Fire after the blast**, from the ignitions to spread across a district. Its first step is in
  the app since 0.7.5, illustrative ([fire after the blast](fire-spread.md)).
- **Whether a building stands, learned:** a network over its members, trained on the solver's
  runs.
- **Forensics from photographs:** damage read from images into the charge inference.
- **A district's result walked at full scale** on a Vision Pro or iPad, from a kept timeline. The
  iPad viewer's first step, replaying a Mac's kept runs, is under [usability](#usability-in-parallel);
  the Vision Pro waits on what [the spatial viewer](spatial-viewer.md#what-blocks-the-vision-pro-step)
  lists.

## Things tried and set aside

- **Fixes for the wrong cause.** A fine mesh of the validation slab collapsed, and nonlocal
  crushing, a stronger hourglass cap, a frozen compressive rate factor and wider crushing
  bands were each tried before tracing one element through the collapse found the two real
  errors (Poisson swelling counted as cracking; a missing normalisation in the compressive
  rate law). Nonlocal crushing and a reduced form of the hourglass cap were kept, the first
  switched off by default (and retired in 2026); the rest were removed. The lesson: trace a failing element before
  changing the model.

- **Options retired on 11 October 2026**, after the [case matrix](concrete-strategy.md) found no
  case each served and removing them changed no default result (`blastbench digest` and the
  matrix bit-identical). A model saved with one reads with today's behaviour and a note of what
  was dropped (`StructureModel.retiredOptions`):
  - cracks on the lattice planes and cracks fixed at first cracking (`crackAxes`), which the
    turning cracks superseded; the lattice planes mishandle inclined cracks;
  - keeping a crack's slide out of its opening (`slipWidensCracks`, `--slide-apart`; below);
  - a crack's shear stiffness falling with its width (`crackShearStiffness`, `--crack-shear`),
    which moved no case;
  - nonlocal crushing and a shortest crushing band (`crushLength`, `crushBand`), under 1% on the
    slab;
  - bars taking the strain rate of the element they run through (`barRateAlongBars`,
    `--element-bar-rate`), which ran the fine slab's hinge away;
  - Malvar and Ross's tensile strain-rate law and Malvar and Crawford's for bars
    (`tensionRateLaw`, `steelRateLaw`, `--tension-law`, `--steel-law`): a quarter too stiff on
    Saatci's beams, the spall needing 17–21 MPa, and bars a fifth too strong at these rates;
  - bars spread through the concrete about them (`impact --spread`): mesh-independent, but
    beams too stiff.
- **Keeping a crack's slide out of its opening** (`--slide-apart`): right for one crack, which
  read a 1 mm crack slid 2 mm as 1.9 mm open, but on its own it stiffens every beam that
  depends on sliding cracks, Ando's without stirrups far too much. Kept as an option.
- **Interlock that grows with the pressure across a crack, by default** (Walraven and Reinhardt's
  relations; `--pressed-interlock`): it brings the push-off tests within 0.57–1.03 of the
  measured shear, but breaks Saatci's and Ando's beams under blows they survived and makes OA1
  126–188% strong. Kept as an option. The pressure on the cap alone, without the crack's own
  sliding pressing it, changed neither OA1 nor the push-off paths and stiffened Saatci's heavy
  drops by a tenth; it was not kept.
- **Softening the concrete between cracks sooner, with bars that slip**: a crack inclined to the
  lattice given a band as wide as the staircase of elements it crosses (Oliver), or neighbouring
  cracked elements taken as one crack. The first barely moved the slab or OA1; the second
  brought the slab to 101% but left OA1 40% strong and the tie with the Model Code's tension
  stiffening and crack spacing lost.
- **Bars that slip, by default**: mesh-independent on the slab, OA1 and Saatci's beams, and
  right where perfect bond splits a beam along its bars, but too stiff nearly everywhere else
  (the slab 89%, OA1 150%, heavy drops 8–14% short, Ando's beams a quarter short). Kept as an
  option.
- **Removing concrete cracked open every way, as rubble**, to let a close-in charge hole the
  slab, as the test authors' own model eroded fully damaged elements: it took the lower half of
  the slab over a circle 1.8 m across within 12 ms, made no hole and did not move the slab.
- **Rubble as particles, by default under close-in and contact charges** (stage 3): alone it
  holes less than removal did; with fragments removed it holes Hupfauf's slabs that held too, and
  Wu's S4 at 38, 38 or 14 cm as the threshold moves from 0.5 to 1 mm. Kept as an option, for debris.
- **A crushing zone of its own length, and cracked concrete weaker in compression**, for
  Peterson's struts (12 October): neither moves the six kinds of beam towards their failures; a
  strut must shorten about 2.5 mm to crush and these shorten about 0.3 mm.
- **Closing the space under the close-in slab**, to keep the wave from wrapping under it: the
  trapped air cushions the slab (126 mm peak against 161, and it springs back), so it says
  nothing about the open test.
- **Fixed design factors for strain rate** (UFC 3-340-02): deliberately conservative; they
  predict 121 mm for the slab test against 108 mm measured. The strain-rate laws are the
  default; the factors remain available as an option.
- **A rotating-crack concrete model**: simple and robust, but with no shear transfer across
  cracks it cannot hold together a slab without steel through its thickness.
- **Tension softening scaled by element size in reinforced concrete**: dissipates a crack's
  energy in every row of elements and makes the answer depend on the mesh.
- **Contact between nodes that were once neighbours**: creates energy when the element between
  them fails in compression, and blew a wall apart.
- **Retrieving the Kingery–Bulmash polynomial coefficients and a second open structural data
  set** automatically: the sources found either refused automated access or re-used each
  specimen for several shots. The coefficients, the design manual and the chamber test were
  later supplied by hand.
