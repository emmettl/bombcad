# Stationary building envelopes

Building envelopes keep walls, roofs and openings in the shared air simulation without a
structural mesh. They offer a cheaper representation for neighbourhood exposure studies:
each building still shields and reflects the flow, including waves returning from its
neighbours. They remain stationary throughout a run and predict no deformation or failure.

In the structure editor, **Use Exposure-only Envelope** converts the selected local authored
structure. Its object ID, name, solids and openings survive; materials, reinforcement,
supports and mechanical state are discarded. **Undo** restores the detailed structure.
The resulting buildings appear under **Exposure-only buildings**, where they can be removed.
Geometry editing is done before conversion or in a layout JSON; there is no separate envelope
geometry editor yet. Source-owned imports keep their existing import workflow.

`BuildingEnvelope` and its approximation rules belong to BlastCore in BombCAD. It uses the
existing ContinuumKit `Box` geometry; this milestone introduces no shared-core contract or
package release. Openings are subtracted into bounded box fragments using the same half-open
boundary convention as the air rasteriser. An opening cuts the solids it crosses but not one it
holds whole, as a detailed structure's openings do: a door or a window's glass set in its opening
stays solid in the air, and a detailed structure's annealed glass in an opening becomes a pane. Limits are 2,048 solids/fragments per building,
256 openings per building and 262,144 rigid blocks across a scene (blocks and imports keep
their 2,048); the view draws them all, by a grid of columns once there are more than 256.
Unlike deformable bodies, envelopes have no sixteen-building mechanics limit. Air memory and
resolution still constrain useful scene size.

## Saving and exporting

Layouts encode `buildingEnvelopes` beside the existing geometry, with durable object ownership.
Projects containing envelopes use scene encoding version 6 so older package readers reject
them instead of silently dropping buildings. Projects without envelopes retain their existing
version 3 or 4 encoding, or version 5 for footings and turned support joints. Prototype
envelope packages written as version 5 remain readable and migrate to version 6 on save.
Existing numerical fingerprints are unchanged; envelope geometry
enters new fingerprints while object names and IDs remain excluded.

The viewport draws the subtracted rigid fragments, and ordinary runs retain gauge histories
and the existing pressure/impulse fields. USD exports put each envelope in a separate mesh
with its object ID, name and stationary-envelope representation attached. Opening geometry
also participates in import placement and picking occlusion.

## Surface exposure and loads

An optional `BlastSolver.configureEnvelopeExposure(objects:)` recorder reports the boundary
that the air grid actually resolves. It accepts envelopes and fully pinned detailed reference
bodies at time zero. Moving-body references are rejected. Envelopes are stationary whatever else
moves: beside them other bodies may move, and since 17 October 2026 a moving body never takes the
air beside the faces recorded (the remask leaves those cells air, `remaskPrepare`'s kept air) and
its debris passes the envelopes by, one way, neither loading nor damaging them. A scene of
envelopes alone, or of structures alone, runs as before, to the bit. Loading another scene or
replacing the body set clears the recorder; restarting resets its values.

Every owned solid cell face next to a fluid cell becomes a receiver with area `dx²`, a
position at the voxel face and a normal pointing into air. Interior and exterior surfaces
both contribute. Shared solid faces and domain boundaries contribute nothing, including the
ground attachment. Buildings with overlapping owned solid cells are rejected by the recorder;
a building with no resolved face (buried, or wholly against its neighbours) is kept with none.

After each complete fluid step, a receiver reads the pressure of the air against it. Unrefined,
that is its adjacent coarse fluid cell. Where the air is refined, it is the mean of the finest
cells of that cell touching the face (r² of them refined once, r⁴ twice), their solid ones left
out (`refinedFaceOverpressure` in Solver.metal, since 17 October 2026, as the component histories
below read their faces). This is a cell-pressure
approximation to surface loading, not the solver's wall Riemann flux or a calculated structural
reaction.

Before this, refined air was read through its coarse cell, which holds the mean of its fine
cells' whole depth. That smeared the reflected wave over a coarse cell. On a 6 × 6 × 4 m box's
front wall (`blastbench facade --fine`, 0.5 m cells):

| Air | 10 kg at 12 m: peak, impulse | 40 kg at 20 m, refined twice: peak, impulse |
|---|---|---|
| Uniform at the finest cells (0.25 / 0.125 m) | 51.7 / 55.4 kPa; 192 / 173 Pa s | |
| Refined once / twice, read through the coarse cell | 47.2 / 47.7 kPa; 188 / 167 Pa s | 54.2 kPa, 192 Pa s |
| Refined once / twice, read from the finest cells | 51.7 / 55.2 kPa; 191 / 172 Pa s | 62.3 kPa, 196 Pa s |

The refined runs now match the uniform ones within 0.6%. The reading costs nothing measurable,
and runs without refinement read as before, to the bit. The component histories, and through
them the panes, walls and breaches that vent the air, read the same way. So does the exposure
plane, which takes the finest cell holding each point (`finestPointPressure`). The gauges, the structure's
coupling, and the peak and impulse fields already took the finest cells.
The initial pressure participates in the peak; temporal integrals use right endpoints for
every accepted fluid interval, including a clipped final interval. Time-limit no-op steps add
nothing. A changed solid/fluid pair marks the receiver invalid.

Snapshots retain current overpressure (Pa), peak positive overpressure (Pa), positive pressure
impulse (Pa s) and signed pressure impulse (Pa s). Summing `-normal × area × overpressure`
gives an estimated force in N; using signed impulse gives an estimated vector impulse in N s.
Signed accumulation preserves suction and cancellation between opposite faces. The core
recorder is opt-in. The app automatically enables it for scenes containing envelopes, with
deformable structures or without; other ordinary scenes allocate no surface recorder.

The Run tab's **Building surface exposure** section selects an owner and shows its recorded
window, resolved area, maximum surface overpressure, area-weighted mean positive impulse,
summed positive loading, current force vector and signed impulse vector. The positive scalar
sum integrates pressure impulse over every resolved interior/exterior face; it is not the
resultant vector impulse. Readouts refresh alongside the chart, up to ten times a second.
The GPU still records every fluid endpoint, so display cadence does not skip integrals.

Pause a run to **Export Surface Records…** as JSON, with individual face locations, normals,
areas and pressure exposure. Exports are snapshots of the current finite observation window.
Reset clears the live results. The viewport continues to show the existing pressure and
impulse fields; the numerical surface inspector does not add a separate surface colour map.

**Keep Run** stores compact per-building summaries with stable owner IDs. They appear in
saved-run inspection and CSV exports, where their values are labelled at the end of the
recorded window. Individual face arrays are exported separately rather than embedded in
every kept result. Results containing these summaries use saved-run encoding version 3;
earlier records remain readable and retain their encoding when they lack surface results.
These diagnostics do not enter the numerical input fingerprint.

Headless runs collect the same summaries. To write full surface records alongside a kept run:

```sh
.build/release/BombCAD run envelope-layout.json --duration 0.12 --out envelope-run.bombcad --envelope-results surfaces.json --csv exposure.csv
```

`--envelope-results` requires a scene with envelopes (other bodies may move beside them) and at least one
resolved exposed face. It refuses a pre-existing destination. Unavailable surface
recording does not prevent ordinary blast runs, but an explicitly requested surface export
fails with its reason instead of writing absent results as zeros.

## Envelope components and their pressure histories

For damage estimates on envelope buildings ([built](#damage-for-envelope-buildings-built)),
`BlastSolver.configureEnvelopeComponents(objects:options:)` records the load on each part of a
building that responds on its own: stage 1 of that work. The definitions are agreed with the
damage model that reads them (`$BOMBCAD_DATA/envelope-damage/component-spec.md`, v1.2).

**Components** (`BuildingEnvelope.components(owner:cellSize:)`, from the geometry alone):

- A solid whose smallest size is at most 1 m and at most half its middle one is a **wall** (thin
  in x or y) or a **slab** or **roof** (thin in z; a roof when nothing of the building stands
  above it). It is cut at its supports first: a wall where a slab crosses its height or another
  wall meets it inside its length, a slab or roof where walls meet it from below. Then each piece
  is cut into equal panels at most 6 m wide, and 3 m tall where no slab or roof holds the wall;
  slabs and roofs at most 6 × 6 m. Cuts are snapped to the air grid. Each panel is a component,
  with which of its four edges are supported (on another solid or the ground).
- Other solids are **blocks** (map buildings): each side in **façade** strips a storey (3 m) tall,
  a remainder under a metre joining the strip below, and a **roof**. Columns are left out.
- **Panes** (`BuildingEnvelope.panes`, new) are glazing, solid in the air: a one-way damage model
  takes a pane as closed until it fails, so it records the reflected load the glass carries. Each
  is one component, held on four edges. A detailed structure's annealed glass becomes panes when it
  is converted to an envelope, and scenes with panes save at scene encoding 10. Glass is thinner
  than a cell, so a pane takes cells of its own in the air (`BuildingEnvelope.paneCells`, since 17
  October 2026): across it, those whose centres lie in it; through it, those in a solid of the
  building holding it whole (its wall, where the glass is set in the wall without an opening), or
  else the one its middle plane crosses. They are solid from the start and carry the pane's load.
  Before, a pane in a cut opening crossed no cell's centre, so its window was open in the air and
  the pane recorded nothing, and glass set in a wall had its load counted as the wall's (see
  [validation](validation.md#glazing-in-the-air) for what that changes). In refined air's patches
  the pane takes the layer of finer cells its middle lies in (`Box.holdingCells`), so its window is
  closed there too.

Ids are `<owner>/<kind>/<source>.<panel>`. The street study's buildings come out as one panel a
wall and one roof panel.

**Histories** (`envelopeComponentHistories()`): after every complete fluid step, each component's
two sides, the faces whose normal points outward and those pointing in, are averaged over their
faces (the surface recorder's cell-centre pressures, by one GPU thread a component in a fixed
order). Each step's value is integrated into 0.1 ms bins by its overlap with them, so the impulse is
exact whatever the step; the peak of each side, and of the net (outer less inner, pushing inward),
is kept from every step. Options: the bin width; the window; a memory budget (256 MB by default)
that widens the bins to a whole multiple when needed and says so; per-bin maxima (twice the
memory); openings recorded as panes in the open opening, for what the inside sees once glass
has gone; and windows that start when the blast reaches a component (`windowFromArrival`, the
start in `windowStartS`), so that across a district the window need cover only one building's
load. Since 18 October 2026 the blast has reached it when either side's mean overpressure passes
500 Pa (`arrivalPa`; 0 for the air's first waking, as before, and as options saved before then
read). The air wakes a tile and a margin ahead of the shock: on Beirut's 8 m cells that opened the
windows about 0.35 s before the load (0.13 s on 3 m), and on refined air, whose weak disturbances
woke it farther ahead, closed most of a 0.5 s window before the load came. Steps past the window are not binned and the history says `truncated`. Components with no
face on the air are left out. In refined air a face reads the finest cells against it (their mean), not its coarse
cell, which averages them over the whole cell: on a wall facing 0.5 kg at 3 m, 0.5 m cells refined
to 0.25 m read 24.3 kPa fine and 21.9 kPa coarse, against 24.4 kPa on uniform 0.25 m cells.
Refinement follows the shock and leaves a wall once it has passed; `refinementHoldsEnvelopes`
(Pa) holds it in the air beside the recorded faces while that air is loaded past it, so that a
façade's positive phase stays fine too (at 20 ms, when the shock has gone, the wall's impulse
within 0.4% of uniform 0.25 m cells with it, 8% high without).

Headless runs write them with `--envelope-histories <file.json>`; kept runs do not store them yet.
Recording leaves the air bit-identical, and each side's binned impulse equals the mean of its faces'
own integrals (tests in `EnvelopeComponentTests.swift`).

**Equivalent uniform loads** (since 18 October 2026). A one-way model takes its load as uniform,
but the air's is not. A close-in charge loads a panel's middle most. The blast clears round its
edges: ADBLAST's cladding ribs at the sides take a quarter less than the middle ones. A component's
mean pressure weighs its edges as much as its middle, where the bending is. So each wall, slab, roof
and pane is also recorded as Biggs's equivalent uniform load, ∫p φ dA / ∫φ dA, its faces weighted by
the shape φ of its plastic mechanism (`EnvelopeComponentHistory.plate`):
- along an axis held at both edges, a hinge at the middle, 1 − |2s − 1|;
- from the one edge held, rotation about it, s (a freestanding wall's foot);
- along an axis held at neither edge, uniform;
- a component held nowhere is taken as held all round, as its damage takes it.

A second load, the **strip** (`EnvelopeComponentHistory.strip`), is the middle third across the
span, weighted along it. Across is the axis held at neither edge, else the longer. It is for
profiled sheeting, whose ribs span on their own and do not share their load sideways as a plate
does.

Damage, and venting's walls and panes stepped with the air, use the plate, or the strip for a
sheeted wall or roof. `EnvelopeComponentLoad(history, whole: true)` keeps the plain mean. Both loads
are further entries in the recorder, each face's pressure scaled by its weight (1 for the
components' own, so their histories are unchanged to the bit, tested). They are kept only if they
fit the memory budget at the bins' width the components alone take, so a district's bins never
widen for them.

**Cost.** Memory is components × bins × 8 bytes, plus about 17 bytes a face (with its weight): at
0.25 m, the street's 4 buildings (20 components, 120 ms) take 0.37 MB, the 64-building
neighbourhood (320 components, 60 ms) 4.4 MB. The equivalent uniform loads triple the bins and
read about 2.3 times the faces: at 0.5 m the neighbourhood's 2.5 MB becomes 6.9 MB. Their time is
in `scenebench envelope-histories`' *bands* variant, against the histories without them. Each step, a SIMD group a component reads the flags of the tiles of
air its faces lie in. A component whose air is all still is finished there, from the still air's
pressure added as its faces would be (the same bits, tested). The awake ones are listed for two
indirect dispatches: a threadgroup of 256 a component reading its faces (a face in a still tile reads
the still air), then a SIMD group a component summing them in a fixed order. A step with nothing
awake runs only the first pass. The surface recorder skips faces in still air the same way, with
the same bits, which every envelope run gains from.

Timed with `scenebench envelope-histories --dx 0.25 --rounds 7`, interleaved, on a quiet M4 Max
(every GPU slot free, load under 4; 16 October 2026), as the median of seven rounds:

| | Street, 120 ms | Neighbourhood, 60 ms |
|---|---|---|
| Surface recorder skipping still air, against reading every face | 1.00 | 0.81 |
| Histories too, against the surface recorder as now | 1.07 | 1.10 |
| Histories too, against the surface recorder as it was | 1.07 | 0.90 |

Earlier versions of the histories, against the surface recorder reading every face: a thread a
component, +80–130% (timed under load); a thread a face, then summed, with still components
skipped, +5.2% and +14.4%.

What remains is about 20 µs a step, on steps of 0.27 ms (the street) and 0.19 ms (the
neighbourhood): three small dispatches when anything is awake. Sharing the surface recorder's face
reads would not remove it: only awake components read cells, and they are a small part of it.

## Matched building study

```sh
swift build -c release --product scenebench
.build/release/scenebench envelopes /tmp/envelope-study --source-revision=$(git rev-parse HEAD)
python3 Scripts/check-building-envelopes.py /tmp/envelope-study --summary /tmp/envelope-study/summary.json
python3 Scripts/plot-building-envelopes.py /tmp/envelope-study --out /tmp/envelope-study/figures
```

`--quick` runs six 12 ms smoke cases. It establishes operation and initial boundary matching;
the full study is needed to follow the wave through the buildings.

The full matrix uses the [street study's](street-interaction.md) isolated, paired and
four-building layouts, with a conventional 2 kg TNT-equivalent source, fixed 1 m deposition
radius and a 120 ms observation window. The detailed references use 0.5 m solid elements,
with every node restrained. Comparing
against freely responding buildings would confound the cost of the representation with the
physics deliberately removed by an envelope.

Each layout runs at 0.5, 0.25 and 0.125 m uniform air spacing and at 0.5 m refined by two.
Additional cases exercise a doorway and roof opening, source-normalised conservation with
closed boundaries, half CFL at 0.25 m, separate stage profiling and unrecorded replays.
The fixed spatial probes remain 0.5 m apart at 1.5 m height. Comparisons exclude the union
of solid-touching probes across both representations and all resolutions, a 3 m source
radius and a 1 m domain-edge margin. Surface comparisons match physical voxel-face positions
and normals, retaining any unmatched-face count.

Representation gates require matching boundary classifications and surface faces, peak
relative L1 differences below 10% and positive-impulse differences below 5%, both on maps and
surfaces, total surface positive loading differences below 5% and vector impulse differences
below 10%. Total-load comparisons include every resolved face, including any unmatched faces.
These gates assess the approximation against the pinned numerical reference;
they do not establish physical accuracy. Spatial sensitivity uses the finest grid as a
reference. The finest grid itself has no finer or half-CFL companion here.

Load histories sample force at eight-step batch endpoints. Their cumulative signed impulse
includes every accepted fluid step, while force extrema between batch endpoints can be missed.
Gauge histories retain every fluid endpoint. The metadata report stays readable; raw maps,
surface records, gauge/body histories and load histories are separate lossless gzip files.

The retained M4 Max [report](../Benchmarks/BuildingEnvelopes/m4-max/report.json) contains 57
runs produced by revision `6710af3952c14bb263fe2c3de0279d09613ee09f`; its
[checked summary](../Benchmarks/BuildingEnvelopes/m4-max/summary.json) contains 14 representation
comparisons, 20 sensitivity comparisons and four scaling sizes. Every representation pair
has identical spatial maps and surface records, including the opening fixture. The matched
faces, total surface positive loading and vector impulse therefore have zero differences.
The unrecorded and profiled replays also retain identical maps.

![Matched detailed and envelope street exposure](building-envelopes/exposure.png)

The plot uses common square-root colour scales, omits the 3 m source neighbourhood and shows
stencils touching solids in grey. Enclosed air remains visible inside the buildings.

Envelope equality does not remove air-grid sensitivity. For the street's 4,272 common probes:

| Air setting | Peak relative L1 | Impulse relative L1 | Mean arrival difference |
| --- | ---: | ---: | ---: |
| Uniform 0.5 m versus 0.125 m | 46.48% | 12.78% | 1.006 ms |
| Uniform 0.25 m versus 0.125 m | 19.76% | 1.87% | 0.391 ms |
| 0.5 m refined by two versus 0.125 m | 22.75% | 9.43% | 0.553 ms |
| Uniform 0.25 m, half CFL versus nominal CFL | 2.62% | 1.34% | 0.097 ms |

The detailed and envelope curves coincide because their resolved boundaries and air fields
match. Adaptive maps read restricted coarse state, rather than the sharpest fine-cell peak.
The finest result is a numerical reference, not a converged or measured answer.

![Air resolution sensitivity of both representations](building-envelopes/sensitivity.png)

Closed companions have identical conservation residuals: mass drift is 0.02755% of injected
source mass and energy drift is 0.00107% of source energy, both below the 0.3% gate.

## Scaling study

The scaling runs compare 1, 4 and 16 pinned detailed buildings with matching envelopes, then
run 64 envelopes. Air spacing is 0.5 m and the cutoff is 60 ms. Domain extent grows with the
building count, so total air-cell count grows too. The largest scene need not have exposed
every building by that cutoff; this is a computational scaling study, not complete loading
of a neighbourhood.

Each paired size has three repeats with alternating execution order. Surface recording is
disabled for scaling, and spatial recording remains enabled on both representations.
The report retains each wall/GPU timing, setup time and solver GPU-buffer footprint.
Stage-profile replays separate air, mechanics, coupling and observation; their stage sum
omits encoder gaps and profiling adds overhead. Repeated local timings still vary with
background work and hardware.

Measured medians of three runs on M4 Max, with memory in decimal MB:

| Buildings | Detailed buffers | Envelope buffers | Detailed wall time | Envelope wall time | Detailed GPU time | Envelope GPU time |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 3.80 MB | 2.51 MB | 0.363 s | 0.134 s | 0.295 s | 0.057 s |
| 4 | 9.59 MB | 4.81 MB | 1.201 s | 0.140 s | 1.122 s | 0.062 s |
| 16 | 28.62 MB | 11.64 MB | 5.031 s | 0.143 s | 4.877 s | 0.066 s |
| 64 | — | 34.21 MB | — | 0.158 s | — | 0.075 s |

![Computational scaling with the building count](building-envelopes/scaling.png)

The 16-building short-window wall-time ratio is 35.1, but it includes the different amount
of still-air work as well as removed mechanics and coupling. Detailed boundaries keep nearby
air awake for moving-mask/debris processing; envelopes can skip untouched tiles. Extending
the window until distant buildings are exposed would change this balance.

The finer four-building street offers a longer-window comparison. At 0.125 m, a single
120 ms run took 51.79 s wall and 50.55 s GPU with detailed buildings, versus 18.92 s wall and
17.95 s GPU with envelopes. Reported solver buffers fell from 514.84 to 301.22 MB. These are
single local observations; the full-resolution air remains a substantial cost.

The separate 0.25 m profiled replays recorded 2.01 s of mechanics and 0.91 s of coupling for
the detailed scene, both zero for envelopes. Recorded air time was 0.77 s and 0.51 s,
respectively, and observation was 0.12–0.13 s. Stage sums omit encoder gaps, and their
profiled command times (8.34 s and 3.83 s) include extra encoder overhead; use the ordinary
runs for throughput comparisons.

## Shell geometry diagnostics

The earlier shell-reference matrix is retained separately in
[`Benchmarks/BuildingEnvelopes/shell-reference`](../Benchmarks/BuildingEnvelopes/shell-reference).
It does not satisfy the matching-boundary acceptance gates. Diagnose it with:

```sh
python3 Scripts/check-building-envelopes.py Benchmarks/BuildingEnvelopes/shell-reference --diagnostic --summary /tmp/envelope-shell-summary.json
```

The shell mesh joins panels on midsurfaces and its sampled boundaries differ from the authored
box union at some junctions and opening rims. Closed-building probe masks match, but resolved
surface faces differ on the finer grids. In the doorway/roof-opening fixture, one horizontal
probe changes solid classification and the surface sets have 16 unmatched faces at 0.5 m
air spacing and 131 at 0.25 m. Treating those runs as a strict check of envelope geometry
would hide the shell approximation.

The opening fixture's far-field map impulse differs by 1.23% at 0.5 m and 0.83% at 0.25 m,
while the total surface positive loading differs by 11.73% and 6.68%, respectively. The
corresponding vector impulse differences are 24.13% and 34.94%. Far-field agreement therefore
does not establish agreement in surface loading. The matched-solid study isolates the cost
of removing mechanics; this diagnostic matrix records the consequences of changing the
resolved boundary as well.

## Envelopes from imports and map data

Envelopes can also come from geometry made elsewhere, so that a neighbourhood of real buildings
costs what its blocks cost. The code is `Sources/BlastModel/EnvelopeImport.swift`,
`MapBuildings.swift` and, for IFC windows and doors, `Sources/BombCAD/IFCOpenings.swift`. Each
envelope made this way records where it came from (`Scenario.envelopeSources`), which sets its
[standing](standing.md): an approximation for imports, illustrative for map data.

### IFC and other imports

**Use as Exposure-only Envelope** (Run ▸ Imported geometry), or **Use All as Exposure-only
Envelopes** for a group of them, turns an attached rigid import into a building of its own:

- its sampled boxes become the envelope's solids: walls, slabs, roofs, columns and every other
  element the import kept;
- IFC windows and doors become openings, cut as their placed bounding boxes from every solid they
  cross. Windows and doors the importer left out, because their meshes are not closed (the usual
  case: all 24 windows and 14 doors of the duplex fixture fail its watertight check), are read back
  from the retained IFC bytes for their bounds alone. An OBJ or STL import has no elements, so no
  openings;
- the import is removed, so that its geometry is not counted twice, and its note says what was
  kept. Element identities, materials and the link to the source are not kept; Undo restores the
  import.

Limits are the envelopes': 2,048 solids and 256 openings a building, and 262,144 rigid blocks
across a scene.

**Checked against the same building as rigid obstacles** (`EnvelopeImportStudyTests`, run with
`BOMBCAD_ENVELOPE_STUDY=<folder>`; 10 kg 8 m in front, 80 ms, surfaces recorded on both, the
rigid import through an observer built from its boxes):

| Building, cells | Envelope against the rigid import | With the left-out windows and doors cut |
|---|---|---|
| House, 0.5 m | identical: 278 solid cells, 824 faces | no windows or doors: identical |
| House, 0.25 m | identical: 2,181 cells, 4,087 faces | identical |
| Duplex, 0.5 m | identical: 2,391 cells, 4,880 faces | 29 cells cut; maps 0.10% (peak), 0.51% (impulse); surface loading 0.74% |
| Duplex, 0.25 m | identical: 23,512 cells, 24,941 faces | 100 cells cut; maps 0.06%, 0.24%; surface loading 0.35% |

The envelope is the rigid import to the bit: the same cells in the mask, the same maps and the
same face-by-face surface records. Cutting the windows' and doors' bounds opens a little more
than the holes the converter cut in the walls (frames, sills, reveals): under 0.6% on the maps and
0.8% on the summed surface loading. The net vector impulse changes by 4% and 17%, a small
residual of large opposing face loads, as in the matched study above. Converting takes
milliseconds; reading the 38 windows' and doors' bounds back from the IFC 0.4 s; runs take what
the rigid import's do (0.6 and 3.6 s). Openings raise the duplex's fragments from 63 to 148 at
0.5 m and from 142 to 332 at 0.25 m, which is what limits how many such buildings a scene holds.

### Buildings from map data

**Map buildings** (Run tab) reads building footprints from an OpenStreetMap extract (`.osm`) or
GeoJSON that you supply; BombCAD downloads nothing. Closed ways tagged `building`, and
multipolygon relations (their outer and inner ways joined into rings, inner rings as courtyards),
are buildings; `building:part` is left out, as it lies within its building. GeoJSON Polygons and
MultiPolygons with a `building` property are buildings, or every feature where none has it.

- **Placement.** Longitude and latitude become scene metres by a local equirectangular mapping
  about the scene's corner (the buildings' south-west corner by default). A footprint is
  rasterised on the grid's cells, a cell in where its centre is inside (even–odd over the rings,
  so courtyards stay open), and merged into rectangles: the 13 synthetic buildings make 17
  boxes. Each stands on the lowest point of the [terrain](terrain.md) under it, if there is one,
  and is a solid block: no interior, openings or roof shape.
- **Heights.** `height` (metres, or feet as `40 ft` or `40'6"`), else `building:levels` plus
  `roof:levels` at 3 m a level, else an assumed two levels (6 m); `min_height` or
  `building:min_level` lifts the bottom. The report counts each source.
- **Construction,** from `building:material` (`EnvelopeConstruction.fromMap`), for the one-way
  damage below and the [fire after the blast](fire-spread.md):
  - `concrete` or `reinforced_concrete`: 0.2 m reinforced concrete, 0.3% each way;
  - `brick`, `stone`, `masonry`, `sandstone`, `limestone`, `granite`, `cement_block` or `block`:
    0.215 m unreinforced masonry;
  - since 31 October 2026, `wood`, `timber_framing`, `timber`, `wood_frame` or `log`: walls and
    roof of [cross-laminated timber](#cross-laminated-timber) 0.105 m thick (three lamellae). It
    is the one timber the damage model has, and a map's wooden building is more often a light
    frame than CLT, so its thickness and its kind are assumed, and said so in its detail;
  - anything else, or no tag: the default, assumed.

  Before 31 October 2026 a wood tag said nothing and the building took the default concrete. That
  rule stays by name, to reproduce earlier estimates: New District ▸ "Wood tags not read (earlier
  estimates)", `--wood-tags ignore` in the headless district benches
  (`MapBuildingPlacement.readsWoodTags`, `DistrictLayout.readsWoodTags`). No map the project has
  used carries a wood tag: Beirut's 14,502 buildings carry no `building:material` at all, so its
  estimates are the same either way, to the byte (emmettl/bombcad-work#38).
- **What is left out**, and said: footprints with fewer than three distinct corners or no area,
  those outside the scene or smaller than a cell, and a later building's cells where an earlier
  one already stands (overlaps go to the first). A roof above the domain is lowered to it.
- **Credit.** OpenStreetMap data is under the Open Database Licence: placing buildings adds
  "Buildings © OpenStreetMap contributors, ODbL 1.0" to the scene's attributions, which the
  Map buildings section shows, and the USD export (`customLayerData.attributions`) and the
  results' CSV carry. Only a small synthetic fixture is bundled
  (`Samples/MapBuildings/synthetic-neighbourhood.geojson`), made up rather than taken from a map.

![Thirteen synthetic map buildings on a 5° slope, 60 ms after 20 kg in the open square](building-envelopes/map-neighbourhood.png)

**Checked** by `EnvelopeImportTests` (footprints where their coordinates put them to a cell, each
height fallback, courtyards, the degenerate cases, overlaps and placement on a slope) and **costed**
by `blastbench terrain --study buildings`: placing the 13 buildings takes 1–3 ms; a run with them
takes no longer than the empty scene (0.75–1.0 times as long: they take cells out of the air), on
flat ground or a slope; recording their 26,000 (0.5 m) or 106,000 (0.25 m) faces costs nothing
measurable.

What is lost against the real buildings: openings, interiors, roof shapes, eaves and anything
under a cell; heights where the map has no tag; and positions and heights only as good as the
map's. They shield and reflect the blast as solid blocks of their footprint, nothing more.

## Scope and verification

Tests compare surface integration with independent per-step CPU pressure accumulation,
including suction, check uniform-pressure cancellation, final-interval clipping and restart,
and verify bit-identical air fields with recording enabled on coarse and refined grids.
Project tests cover mixed scenes, version rejection and Undo/Redo restoring the original
structure. Existing ownership, project and multi-body checks cover compatibility.

The envelopes inherit the existing idealised blast model and grid-dependent geometry.
Openings narrower than a cell can close. Walls and slabs thinner than a cell take the layer of
cells their middle lies in (since 17 October 2026: before, a wall between two cell centres vanished, its faces
recorded nothing and the blast passed through it), so they are a cell thick in the air. Fixed geometry cannot represent broken
windows, collapse, debris or evolving shielding. This establishes stationary exposure
behaviour and its computational cost; it does not validate invented buildings against
measurements or establish kilogram-to-kiloton physical coverage.

## Damage references

For a damage model on envelope buildings (below), the street study's layouts are run with the
detailed buildings free to respond: `scenebench envelope-damage`, which records each component (wall,
roof, glazing pane) under the ids the envelope's components will have. The buildings and the charge's
standoff are the street study's, in a domain enlarged to 56 × 48 × 16 m so that afterburning products
are not trapped, on the recommended air at 0.25 m. Each building's walls are 0.2 m reinforced concrete
(one central mesh, 0.3% each way), 0.215 m brick (smeared masonry: shells have no units and joints),
or the concrete with a 6 mm annealed pane 1.5 × 1.25 m in each wall, under a 0.2 m concrete roof, as
shells of 0.125 m in 8 layers, settled under their weight before the blast. Each component records its
deflection history relative to its support edges, rotation, residual, failed share and, for a pane,
when it broke; and, under the same rules on the detailed run and on its envelope twin (the same scene
with each building exposure-only), the area-mean pressure on each face of it, binned as impulse.

```sh
swift build -c release --product scenebench
.build/release/scenebench envelope-damage <dir> --layouts=isolated,street --walls=rc,brick,glass \
    --charges=2,10,50 --representations=detailed,envelope
python3 Scripts/summarize-envelope-damage.py <dir> --out Benchmarks/EnvelopeDamage/summary.json
```

The 19 runs of 16 October 2026 (isolated building at 2 to 500 kg, the four-building street at 10 and
50 kg, the pair at 50 kg) are summarised in [`Benchmarks/EnvelopeDamage/summary.json`](../Benchmarks/EnvelopeDamage/summary.json);
the records, with their histories, geometry and material inputs, are kept off the repository. On the
isolated building, the wall facing the charge:

| Charge | Concrete: peak, rotation | Brick | Glass (the facing pane) | Inside, detailed / envelope |
| ---: | --- | --- | --- | --- |
| 2 kg | 1.3 mm, 0.04° | 2.9 mm, 0.08° | broken at 27 ms | 0.1–0.2 kPa / 0 |
| 10 kg | 3.4 mm, 0.10° | 10.9 mm, 0.31° | broken at 20 ms | 0.2–1.0 kPa / 0 |
| 50 kg | 15 mm, 0.43° | 52 mm, 1.49° | broken at 13 ms | 0.4–2.6 kPa / 0 |
| 200 kg | 73 mm, 2.1° | | broken at 8 ms | 1.6–11 kPa / 0 |
| 500 kg | 209 mm, 6.0° | | broken at 6 ms | 6.5–22 kPa / 0 |

Before anything breaks, the envelope twin's loads on each component match the detailed run's within
about 2% (peak net pressure and positive impulse on the facing wall within 0.5–1.6%), so the one-way
model's input is the detailed building's own. The envelope stays sealed: its inside stays at ambient,
where the detailed buildings' insides rise as panes break and walls move, which is the error a one-way
model makes by not venting. The shells' junctions erode first (the walls' top rows at the roof, a
corner column), even at 0.4°; the panels themselves lose no interior element up to 6°, so rotation,
not erosion, marks a concrete wall's damage here. These are references on one mesh and one air grid,
not measured damage, and the brick walls after cracking are the least trustworthy of them
([brick walls](validation.md#brick-walls-debris)).

## One-way damage: single degree of freedom

Each component of an envelope (a wall panel, a roof, a glazing pane) can be given an equivalent
single degree of freedom driven by the load the air puts on it, the air still seeing the building
whole: `SDOFSystem` integrates K_LM m ẍ + R(x) = p(t) per unit area after Biggs (1964) as UFC
3-340-02 (2008) gives it, with a multi-linear resistance, elastic unloading, rebound, and UFC's
load–mass factors through yield. A two-way panel's plastic factor is its yield-line mechanism's
(`EnvelopePanel.mechanismLoadMass`), as UFC 3-340-02's Figure 3-44 charts it: 0.50 for a square
panel, 0.52 at an aspect ratio of 1.2, 0.55 at 1.5 and 0.57 at 2, reaching the one-way strip's
0.66 only for a very long panel; an arching wall keeps the strip's, its mechanism being one-way.
Before this every two-way panel took 0.66 or 0.67, the one-way value (found against the figure in
[reference calculations](reference-calculations.md)). Its elastic factor, 0.68 simply supported
and 0.64 clamped, lies inside UFC Table 3-13's 0.61–0.79. `EnvelopePanel` builds the systems:

- **Reinforced concrete**: the yield-line resistance of a two-way panel on the bars' and concrete's
  dynamic strengths (UFC Table 4-1: 1.17 and 1.19), the stiffness of a clamped or simply supported
  plate (Timoshenko) on the mean of the gross and cracked sections, elastic–perfectly plastic.
- **Unreinforced masonry**: elastic until the largest moment reaches f_t t²/6, then rocking with
  the resistance falling to nothing at a deflection of its thickness; no arching unless the
  construction asks for it ([arching between returns](#arching-between-returns)). A wall with
  storeys above it carries the weight of its own masonry above (its floors' loads are not known)
  and rocks against it, 8 P (t − x) / h² over its height h, as SBEDS treats a wall held by its
  axial load; it takes the larger of the two. For 0.5 m masonry a storey tall and 6 m wide at the foot of
  three storeys that is about 25 kPa, against about 17 kPa from cracking, clamped.
- **A window in each façade strip**: a block's storey strips (map buildings are blocks, with no
  panes of their own) are each taken to hold one annealed pane, 1.2 × 1.5 m unless the
  construction sets another (`facadePaneM`, zero for none), judged on the strip's mean net load
  as a pane is. It counts with the building's panes; it lets nothing into the block, which has no
  room. The standing says so.
- **A mix of panes in each façade**: a construction's `glazing` (`GlazingMix`: pane types with
  their size, thickness and share of the glass, and the glazed share of the façade) gives each
  façade strip a number of panes of each type; each breaks with ASTM E1300's probability,
  1 − exp(−k A σ⁷), for the 60 s stress its load gives it on the large-deflection plate (the
  whole pane at its largest stress), and one deflected past ten thicknesses lets go. A building
  reports, for each side and all together, the panes expected and expected to break and the
  chance that any does (`facadeGlass`, `glass`), which the envelope list and headless lines
  show. Map buildings take a mix by their tag and height: older low-rise (to 10 m; small panes,
  4 mm), apartments (to 30 m; 4 and 6 mm), tall or commercial (6–10 mm, larger), industrial.
  These are assumptions: no survey of glazing by building was found.
- **Annealed glass** (since 17 October): D. M. Moore's large-deflection plate (JPL 80-34) as UFC
  3-340-02's figures 6-52 and 6-53 give it, simply supported, membrane action stiffening it; it
  breaks when its largest principal stress, weighed over time by glass's static fatigue (Brown's
  integral, exponent 16), reaches the median 60 s strength of ASTM E1300's flaw model with the
  whole pane at that stress, or at ten thicknesses' deflection. Before, it was elastic on
  small-deflection theory until its bending stress reached 45 MPa, which broke Monk and Clubley's
  panes at 0.40–0.46 of the measured time ([validation](validation.md#window-glass)).

It matches UFC's worked examples 3A-5, 3A-6(a) and 4A-1 within 1% (`EnvelopeSDOFTests`).

```sh
swift build -c release --product scenebench
.build/release/scenebench envelope-sdof <damage references> [--edges=fixed|simple] \
    [--glass=large|small|large-at-45] [--out=<file.json>]
```

Driven by each component's load on the envelope twins of the [damage references](#damage-references)
and set against the same component of the detailed building free to respond (summaries in
[`Benchmarks/EnvelopeDamage/sdof-fixed.json`](../Benchmarks/EnvelopeDamage/sdof-fixed.json) and
[`sdof-simple.json`](../Benchmarks/EnvelopeDamage/sdof-simple.json)), 16 October 2026:

- **The loads are not the error.** SDOF on the envelope's loads and on the detailed run's own give
  the same rotation (median ratio 1.02 over 87 components past 0.05°); they part only on the side
  and back walls of buildings already breached.
- **Glass**: of 52 panes, SDOF breaks the 45 the detailed buildings break, a median 0.3 ms
  later (0.67–1.31 of the detailed time), and 6 more that the detailed buildings keep, all under
  light loads (a peak net pressure of 3.7–7.3 kPa). The small-deflection panes before it (with
  fixed edges) broke the same 45 a median 1.7 ms early (0.59–1.20) and 7 more.
- **Concrete walls** (34 past 0.1°): with fixed edges SDOF gives a median 0.59 of the detailed
  rotation, unsafe; with simply supported edges 1.19. The facing wall lies between the two
  (at 50, 200 and 500 kg: 0.61/1.19, 0.70/1.24 and 1.03/1.87 of the detailed); side walls of a
  building whose front fails, and roofs under heavy loads (0.16–0.37 at 200–500 kg fixed, 0.27–0.60
  simple), go further than either, as the frame acts and its junctions erode, which no single panel
  sees.
- **Brick walls** (14 past 0.1°): a median 1.10 of the detailed rotation (0.82–2.54), 2.5 times on the facing
  wall at 50 kg where the shells hold on longer than the rocking mechanism (which the masonry
  references after cracking are least trusted on anyway).
- **Under 0.1°** the detailed panels sit on a floor of 0.02–0.04° that SDOF does not have.
- **Cost**: the detailed building adds 14–35 s a building to a 150 ms event on the M4 Max (the
  air alone takes 10–15 s); SDOF takes under 1 ms a building.
- **Not venting**: the envelope's inside stays at ambient, where the detailed buildings' rise to
  0.1–0.4 kPa with concrete walls whole (1.0 kPa behind cracked brick at 50 kg), 1–2.6 kPa once panes break at 10–50 kg and 11–22 kPa at 200–500 kg.
  A one-way fill (each pane an orifice into the room once SDOF breaks it, driven by its outer
  pressure, the room's air compressing adiabatically) gives 0.9, 4.1, 9.1 and 16.7 kPa against
  the detailed gauges' 1.0, 2.6, 11.0 and 22.4 at 10, 50, 200 and 500 kg (0.75–1.60 times the
  detailed peaks; 0.87–2.23 with the small-deflection panes, which broke sooner). It cannot see a
  breached concrete wall (1.6 and 6.5 kPa at 200 and 500 kg). On the same openings UFC 3-340-02's
  leakage fill (§2-15.5) gives 0.92, 4.37, 8.45 and 13.15 kPa, so the orifice is 0.94–1.27 times
  the UFC's own; but through windows this size both stay at 0.15–0.42 of the load the UFC puts on
  the wall behind, where the air through an open window comes within 25% of it ([UFC
  comparison](validation.md#inside-buildings-against-ufc-3-340-02s-loads-through-openings)).
  The air itself can be let in through broken glazing instead: [venting](#venting-glazing-that-breaks-in-the-air).

**In the app.** Runs of scenes with envelopes, structures beside them or not, record each component's load (the
[recorder](#surface-exposure-and-loads) keeps both sides' histories at 0.1 ms) and judge every building
one way as the run goes, at most once a second and again when it stops:

- **Construction.** Each envelope's walls are reinforced concrete, unreinforced masonry,
  reinforced blockwork (grouted or hollow, as a concrete of the masonry's strength) or profiled
  steel sheeting on rails ([profiled sheeting](profiled-sheeting.md#in-the-one-way-damage-of-envelopes))
  or cross-laminated timber ([below](#cross-laminated-timber)),
  with a thickness, a concrete, sheeted or CLT roof, a reinforcement ratio and annealed glass; and, for concrete and
  blockwork walls, their bars in one central mat or in both faces (with the cover), the concrete's
  or the masonry's strength, the bars' yield, and the mass of a cap or canopy carried on a
  freestanding wall's top. These are read from an IFC import's material layers or a map building's
  `building:material` tag ([concrete, masonry or timber](#buildings-from-map-data)); otherwise the default is assumed (0.2 m concrete, 0.3% each way in a
  central mat, 30 MPa, 500 MPa bars, 6 mm glass) and the standing says how many were assumed. The
  editor's Exposure-only buildings section changes them (its Construction group), and projects
  save them.
- **Levels.**
  - Concrete is a range of support rotation between fixed and simply supported edges, judged by
    ASCE/SEI 59-11's limits for single-reinforced slabs: moderate to 2°, heavy to 5°, hazardous to
    10°, failed beyond. Since 18 October 2026 both its rotation and its ductility are taken
    whichever way it went furthest. A wall pushed out (by a charge inside, by its room's pressure
    once its glass has gone, or by its rebound) is judged by the same limits as one pushed in:
    UFC 3-340-02 §4-26.2 designs an element for rebound "for a negative load" by "the same
    equations", and with bars in both faces its rebound resistance is its ultimate. Venting's walls,
    stepped with the air, yield either way too, so a building's walls blown out from inside open
    and its gas leaves ([what this moved](#concrete-judged-either-way)).
  - Brick is cracked or fallen (deflected past its thickness). No citable limits for unreinforced
    masonry without arching were found.
  - Cross-laminated timber by its displacement ductility, WoodWorks TR-18-06.2's limits for CLT in
    bending without axial load: moderate to 1.5, heavy to 1.75, hazardous to 2, blown out beyond.
  - Glass is broken or whole, with the time it broke, and its **hazard** graded (`GlazingHazard`)
    by GSA-TS01's performance conditions and ASTM F1642's hazard ratings: where the glass would
    land, thrown from the middle of the pane at the speed it broke with plus what the load gave
    it afterwards, as a free mass until the load stops pushing in, falling without drag from a
    0.9 m sill: on the floor within 1 m (GSA 3a, ASTM minimal hazard), within 3 m (3b, very low),
    or striking a witness panel 3 m in, at most 0.6 m up (GSA 4; ASTM low to 0.5 m, high above)
    or higher (5, high). A cracked laminated pane held in its frame is GSA 2 (ASTM no hazard;
    [laminated glass](#laminated-glass)); the tests' counts of fragments and perforations are not
    told apart, and skylights are not graded. The building's line
    gives its worst pane. Criteria as Graham's summary of GSA-TS01 (2003) and ASTM F1642 gives
    them. The speed the glass is thrown at is compared with one filmed test, Sandia's windows:
    0.81–1.03 of four panes' measured speeds ([validation](validation.md#sandias-windows)). Where
    the fragments land is not compared. A cased charge's fragments that hole a pane first break
    it then, before the blast if they arrive first, and the building's line counts them and the
    fragments striking its walls ([Fragments](fragments.md#what-fragments-do-to-what-they-strike)).
    With glazing vented, the panes they hole open in the air when they do.
  - A building with a panel past 2° is flagged as beyond the one-way model.
- **Shown.**
  - The sidebar's Envelope building damage section lists each building's levels, its panes broken
    and when, and the inside through them, with the result's standing. Export damage writes it as
    JSON.
  - The view colours each envelope by the worse end of its range: green none, blue glass broken
    alone, yellow moderate, orange heavy, red hazardous, purple failed.
  - Headless, `BombCAD run … --envelope-damage <file.json>` writes the same JSON and prints a line
    for each building.

These are comparisons with the detailed model on one mesh, but for glass, which has two with
measurement and a design standard: Monk and Clubley's twelve timed annealed panes in the
Shoeburyness tunnel, all broken, which the app's glass breaks at 0.82–1.07 of the measured time,
and ASTM E1300's load resistance, whose stresses it gives within 8% and which it breaks at
0.57–0.72 of ([validation](validation.md#window-glass)).
Freestanding walls, walls spanning one way and slabs held on their edges are compared with measured walls and slabs (below).

### Cross-laminated timber

A CLT wall or roof (`EnvelopeConstruction.Kind.crossLaminatedTimber`, `EnvelopePanel.crossLaminatedOneWay`)
spans one way on its outer lamellae's grain over its short span, or stands free as a cantilever
from its foot. It is elastic–perfectly plastic, as the Tyndall tests' single-degree-of-freedom
analyses take it (Karagozian & Case TR-18-06.2, for WoodWorks).
- **Section:** odd lamellae of about 35 mm, of C24 (`TimberProperties.crossLaminatedPanel`).
- **Stiffness:** from the layered section's EI and the shear analogy's GA, as the
  [timber shells](shell-model.md#timber) take them.
- **Resistance:** 8 M / L² (2 M / L² standing free), M the mean bending strength times the
  dynamic increase of 1.28 that Poulin et al. found on CLT panels in the Ottawa shock tube.
- **Load–mass factors:** Biggs's, for a uniform load.
- **Damage:** graded by the displacement ductility limits that TR-18-06.2 (§6.3) draws from
  the same tests (above), blown out past 2. With glazing vented, a blown-out wall opens in the
  air at that ductility.

For the Tyndall buildings' 3-ply walls over their 3.66 m storey:
- **Stiffness:** 1.49 psi/in, against the report's 1.50 for E1.
- **Resistance:** 7.3 psi, against the report's 5.2. The report took the code's allowable stresses
  times its static and dynamic increase factors; here it is the mean bending strength.
- No test of a CLT envelope's damage level is compared; the full-scale buildings are compared with
  the detailed model ([validation](validation.md#cross-laminated-timber-buildings-at-tyndall)).

### Concrete judged either way

Before 18 October 2026, concrete's level took its ductility from its inward deflection only, and
venting's walls yielded only inward. A wall pushed out stayed at "none" however far it went: the
Kasun cubicle's walls, blown out by 80 kg inside, read none at 89° and never opened. They are now
judged whichever way they went furthest ([levels](#one-way-damage-single-degree-of-freedom)).
`blastbench envelope-regrade` runs every sample with envelope buildings, venting on. The other
comparisons were judged both ways (with `BOMBCAD_CONCRETE_INWARD_ONLY` set for the old rule). What
moved:

| Sample or comparison | Inward only | Either way |
|---|---|---|
| Office tower, the two concrete buildings across the street (0.25 m air, 0.2 s) | left: none 9, moderate 7, heavy 2, hazardous 2; right: none 6, moderate 10, heavy 2, hazardous 2 | left: moderate 15, heavy 3, hazardous 2; right: moderate 16, heavy 2, hazardous 2 |
| Transport hub, the concourse | none 35, moderate 3 | none 34, moderate 4 |
| The Kasun cubicle, 80 kg inside | walls and roof none (at 89°); none vented; inside 12–18 MPa to 30 ms | all failed; all five vented from 2.6 ms; inside 61 kPa at 5 ms, 1 kPa at 30 ms; debris's hazardous reach 142 → 129 m |

On the office's neighbours, once their glass had broken, the pressure in their rooms (24–25 kPa)
pushed lightly loaded panels out past their elastic limit. Nothing more failed or vented, and the
panes and inside pressures are unchanged.

Unchanged:
- the process plant;
- the damage references' 19 runs, judged one way;
- the venting checks (the street and the office tower, filled and vented);
- every slab in `blastbench envelope-slabs` (the contest slab, Reynolds's, Wu's, Wang's and
  Mendonça's, both bounds);
- Alsubaei's and Keys's walls in `blastbench envelope-walls`.

The portal-frame warehouse is sheeted, and the terraced houses and large-panel flats are detailed
structures, not envelopes, so none of them is judged this way.

### Fixed supports that yield

A proposal, off by default (`BOMBCAD_FIXED_SUPPORTS_YIELD` turns it on), from a cloud review of 24
December 2026. Nothing below was run on a Mac.

With fixed edges, a reinforced concrete panel or one-way strip is elastic–perfectly plastic on the
clamped stiffness all the way to its ultimate resistance. UFC 3-340-02 and Biggs (1964, chapter 5)
instead let the supports yield first: clamped until the moment at the supports reaches their
capacity, then the simply supported stiffness up to the same ultimate resistance. The clamped line
is stiffer than their equivalent system, by 25% for a one-way strip (384 E I / L⁴ against UFC's K_E
of 307 E I / L⁴, the reference's finding in [reference calculations](reference-calculations.md#biggs-sdof))
and by about 1.8 times for a square two-way panel, whose long edges yield at 0.41 of the yield-line
resistance. With the option on:

- **One-way strips** (`EnvelopePanel.reinforcedOneWay`, fixed): 384 E I / L⁴ to 12 M_N / L², then
  384 E I / (5 L⁴) to 8 (M_N + M_P) / L², which reproduces K_E = 307 E I / L⁴ within 0.1%.
- **Two-way panels** (`EnvelopePanel.reinforcedConcrete`, fixed): the clamped plate until the
  largest moment, at the middle of a long edge, reaches the capacity, then the simply supported
  plate up to the yield line. Both pairs of edges are taken to yield together, where UFC lets the
  long edges yield first and the short ones later, so this is the softer of the two.
- The ultimate resistance, the load–mass factors and the simply supported bound are unchanged, and
  ductility is still measured against the equivalent elastic deflection X_E, which now follows the
  bilinear backbone.

**Against the damage references** (an estimate, not a rerun). The 16 October summaries
([`sdof-fixed.json`](../Benchmarks/EnvelopeDamage/sdof-fixed.json)) keep each concrete component's
ultimate resistance, period, ductility and rotation, and its load's peak and impulse, but not the
histories. `python3 Scripts/reference/fixed_supports_yield.py` rebuilds each component's system
from those (walls taken as 4 × 6 m and roofs as 6 × 6 m, the street study's buildings), drives it with a triangular pulse of the same peak and
impulse, and compares the two backbones. The triangle reproduces the recorded fixed rotations at a
median 0.93 for walls and 0.69 for roofs, so the ratios below are of like with like, not of the
recorded runs. Of the 34 walls past 0.1° of detailed rotation:

| Fixed edges | Median of the detailed rotation | Quartiles |
|---|---|---|
| Recorded (the runs' own loads) | 0.59 | 0.45–0.63 |
| Clamped line, triangular pulse | 0.49 | 0.40–0.57 |
| Supports that yield, triangular pulse | 0.60 | 0.51–0.76 |
| Simply supported, recorded | 1.19 | 0.93–1.38 |

So the option moves the stiff bound towards the detailed buildings by a median factor of 1.22 on
those walls (up to 1.38; 1.10 on the eight roofs past 0.1°), and leaves anything that stays
below the supports' yield as it was. It closes a fifth of the gap at most. The rest is in the
elastic range: walls that never yield at their supports (10 kg, and the side walls at 200–500 kg)
still read about half of the detailed rotation, because the shells' junctions are not clamped. The
reported range, fixed to simply supported, already brackets the detailed buildings on most walls;
this raises its lower end, the unsafe side, where UFC says it should be.

**Levels can fall while rotations rise.** A concrete level needs a ductility past 1 before
rotation grades it (`EnvelopeDamageLevel.concrete`), and ductility is the peak over X_E, which the
bilinear backbone lengthens (by about 1.8 times on a square panel) more than it lengthens the
peak. A fixed panel whose supports have yielded but whose middle has not reached the yield line is
then elastic in UFC's sense and reads none. That is UFC's own measure, but it moves the stiff bound's
level the other way from its rotation. On the damage references no level changes either way (the
script prints them). In BlastModel's tests with the option on, 1,115 of 1,116 pass; the one that
fails is `EnvelopeDamageTests`' facing wall (6 × 4 m, about 350 kPa over 2 ms), whose fixed bound
falls from moderate to none. Grading by the deflection at the supports' yield instead would keep
such a wall at moderate; which measure to grade by is part of the decision.

### Edges held part of the way

A second proposal from the same review, also off by default (`BOMBCAD_EDGE_FIXITY`, a fixity from
0 to 1). Nothing below was run on a Mac.

Supports that yield close only a fifth of the gap above. Most of the rest is elastic: on walls that
never yield, the detailed buildings turn about twice as far as a clamped panel. A wall's edges are
held by the walls, floors and roof it meets, and those turn with it, so they are neither clamped nor
free. With a fixity f, a "fixed" reinforced concrete panel or strip is elastic on the clamped and
simply supported plates' compliances weighed by f and 1 − f (1/K = f/K_clamped + (1 − f)/K_simple),
until the moment at its edges, taken as f times the clamped plate's, reaches their capacity; then it
follows the simply supported plate to the same yield-line resistance. Fixity 1 is supports that
yield, 0 the simply supported panel with the fixed panel's resistance. Weighing compliances and
scaling the edge moment by f are approximations of a plate on rotational springs, not its solution.

On the damage references' walls past 0.1° (the same triangular pulses as above; median share of
the detailed rotation, `python3 Scripts/reference/fixed_supports_yield.py`):

| Fixity | All 34 | 10 kg (3) | 50 kg (16) | 200 kg (7) | 500 kg (8) |
|---|---|---|---|---|---|
| 1 (supports that yield) | 0.60 | 0.51 | 0.74 | 0.50 | 0.66 |
| 0.5 | 0.85 | 0.89 | 0.85 | 0.64 | 0.82 |
| 0.35 | 0.90 | 0.99 | 0.92 | 0.71 | 0.84 |
| 0.2 | 0.97 | 1.09 | 0.99 | 0.74 | 0.85 |
| 0 | 1.07 | 1.20 | 1.09 | 0.76 | 0.87 |

A fixity of about 0.35 brings the 10 and 50 kg walls within 8% of the detailed rotation. At 200
and 500 kg no fixity does: even simply supported, the walls read 0.76–0.87, since there the
frame acts and its junctions erode, which no single panel sees (as above). The triangle reads the
recorded fixed rotations at 0.93, so on the runs' own loads the best fixity may be a little higher.

Limitations: one building type (6 × 6 m, 0.2 m walls and roof, one storey) and the detailed model
as the referee, not measured walls. A long wall continuous over many bays, or a wall under a heavy
slab, is held more firmly; a fixity belongs to a construction, not to every building. The same
cautions as above hold before it could be a default: the live response's retraining, the reruns,
and levels that can fall as X_E lengthens.

**Before it could be the default** (the user's decision):
- the live drag's learned response was trained on this SDOF (`LiveResponse`), so it would need new
  data (`scenebench response-data`) and retraining to agree with the full estimate again;
- `scenebench envelope-sdof` rerun on the damage references with the option on, to replace the
  estimate above; `blastbench envelope-slabs` and `envelope-walls` (the contest slab, Reynolds's,
  Wu's, Wang's and Mendonça's slabs, Alsubaei's and Keys's walls) rerun for both bounds; and
  `blastbench envelope-regrade` over the samples;
- the protective design and charge inference, which grade concrete through the same systems,
  rechecked against their tests on the Mac.

## Freestanding walls

A wall whose foot is held (on the ground or a slab) and whose top is not is judged as a cantilever
rather than a panel on its edges; a slab or canopy on its top holds it only if it also rests on another
wall. The load is the recorder's, turned to push from the face the blast strikes (a wall standing
alone has no inside to tell which face is its outer one). `EnvelopePanel`'s cantilever systems:

- **Reinforced concrete**: the base's moment capacity on dynamic strengths, the ultimate unit
  resistance of a cantilever under a uniform load r_u = 2 M_N / L² (UFC 3-340-02 Table 3-1), the
  stiffness 8 E I / L⁴ (Table 3-8) on the mean of the gross and cracked sections, Biggs's load–mass
  factors for a cantilever, 0.65 elastic and 0.66 plastic (UFC Table 3-12), and the support rotation
  atan(top / L) (UFC Table 3-5), graded by ASCE/SEI 59-11's limits as panels are. A mass carried on
  its top (a canopy) adds M / (K_M L) to its mass per area, but only as built: the app does not count it.
- **Unreinforced masonry**: elastic on its gross section until its base cracks, at the moment
  (f_t + σ) t² / 6 with σ its weight's stress there (f_t nothing for a wall stood on the ground), then
  rocking about its base's leeward edge as a rigid block, its weight resisting by ρ g t (t − x) / L at
  a top deflection x, nothing once the top is a thickness out and its weight passes over the edge;
  followed for 3 s after the load, so that a slow topple is seen. Graded uncracked, cracked or fallen.

```sh
swift build -c release --product blastbench
.build/release/blastbench envelope-walls [--cases alsubaei-half,keys-WR1A,…] [--out <dir>] [--from <dir>]
```

Each wall is put in its test's scene as an envelope (`PerimeterWallTests`' and `MasonryDebrisTests`'
geometry and charge, the wing walls rigid, the recommended air on 50 and 100 mm cells), its loads
recorded, and judged as built (its bars, depths and strengths), and by the app's own assessment of the
construction one gives it in the editor, first with what the construction could say before 17 October
2026 (a central mat, the default strengths, no cap, blockwork as concrete), then with its bars in both
faces, its strengths, the canopy's mass and reinforced blockwork:

| Wall | Charge | Cantilever, as built, on the mean load / the equivalent load | The app on the mean load, before / now | Measured | The detailed model |
|---|---|---|---|---|---|
| Alsubaei, half-scale concrete, 1 m high, 0.2 m | 14 kg ANFO at 2 m | top 97 mm, 5.5°, hazardous / 76 mm, 4.3°, heavy | 4.2°, heavy / 5.4°, hazardous | light cracking at the foot, no significant deformation (after 12 shots) | clamped: top 37 mm (2.1°); on its footing in sand it rocks, 196 mm |
| Alsubaei, canopied concrete, 2 m stem, 0.4 m | 125 kg at 4 m | top 62 mm, 1.8°, moderate / 60 mm, 1.7°, moderate | 7.2°, hazardous / 1.7°, moderate | unfaced: cracks at the foot and across the back, no significant deformation; foam-faced: 7–35 mm at mid-height | clamped: top 54 mm, mid-height 25 mm |
| Alsubaei, reinforced blockwork, 2 m, 0.4 m | 25 kg at 4 m | top 32 mm, 0.9°, moderate / 28 mm, 0.8°, moderate | 0.4°, moderate / 0.9°, moderate | top 28 mm; bed joints cracked | top 37 mm |
| The same | 125 kg at 4 m | 12.0°, failed / 9.5°, hazardous | 5.4°, hazardous / 11.8°, failed | collapsed | comes apart |
| Keys, single-leaf brick, 2 m, 102.5 mm, WR1A / WR1B / WR2C | 41 kg TNT at 10.6 / 13 / 15 m | falls at 0.06 / 0.10 / 0.14 s / 0.06 / 0.10 / 0.15 s | the same | all broke and fell | falls as one column |

The cantilever's columns are on the mapped start since 19 October 2026. On the balloon they were
first run on, every Alsubaei wall read within 2% of these (the half-scale wall 94 and 74 mm, the
blockwork at 125 kg 11.8° and 9.3°) and the brick walls fell 0.01–0.03 s later.

**On the equivalent load** (18 October 2026, [above](#envelope-components-and-their-pressure-histories)),
the walls are judged as the app now judges them. Weighted by rotation about the foot, a load
heaviest low on the wall counts for less than its mean says:
- the blockwork at 25 kg comes to 28 mm, the measured 28;
- the half-scale wall comes down from hazardous to heavy, nearer the light cracking seen;
- the blockwork at 125 kg comes to 9.5°, hazardous, short of the 10° that fails it, where it
  collapsed: a miss, on the unsafe side, which the mean's 12.0° had not made;
- the brick walls fall as before.

The mechanism's shape, which decides the 125 kg wall, has no load map to be checked against:
Alsubaei's gauges stand on pipe columns behind the walls, and Keys gives one measured load a
panel.

Five of the seven outcomes are as measured on the equivalent load, six on the mean. The account below is of the mean's. Six of the seven outcomes are as measured. The miss is the half-scale wall, which both the
cantilever and the detailed model bend far past the light cracking seen: the safe side, and the
validation record's air gives that close-in ANFO wall a load a tenth above the design curves', which
may be more than it took. The blockwork's top is within 16% of its double-integrated 28 mm. The
concrete cantilever goes further than the detailed wall clamped (94 against 37 mm, 61 against 54),
as SDOF's elastic–perfectly plastic far-range strengths would: the detailed bars harden and strengthen
with their rate. With the construction able to say what the walls were (bars in both faces, the
strengths, the canopy's mass, reinforced blockwork), the app's own assessment gives what the bench
gives on all seven; before, it erred where it could not. Keys's walls fall within 0.2 s of
the shock where the detailed walls take about a second to topple: once a 102.5 mm wall's top is a
thickness out, nothing holds it.

## One-way walls

A component held on exactly two opposite edges (a wall between a floor and a slab with its sides
free) spans one way between them: `EnvelopePanel`'s one-way strip, with r_u = 8 M_N / L² simply
supported or 8 (M_N + M_P) / L² fixed (UFC 3-340-02 Table 3-1), the stiffness 384 E I / (5 L⁴) or
384 E I / L⁴ (Table 3-8) on the mean of the gross and cracked sections, and Biggs's load–mass factors,
0.78 or 0.77 elastic and 0.66 plastic (Table 3-12); concrete as a range between the two ends, by
ASCE/SEI 59-11, and masonry with fixed ends as panels are.

M. Hayman's six third-scale reinforced masonry walls (MASc, McMaster, 2014; `Fixtures/Hayman2014`)
are one-way, 1 m between rods top and bottom, 63.3 mm thick and fully grouted, with a layer of D4 or
D7 bars in every cell at mid-thickness, each shot once by 6, 12 or 30 kg of TNT-equivalent at 5 m,
the reflected load on each measured. Each wall's strip, simply supported and built as tested
(f′m 20.8 MPa, E_m 11.8 GPa, bars yielding at 478 or 484 MPa, the density taken as 2,100 kg/m³, not
given), driven by its measured load as a triangle of its peak and impulse
(`blastbench envelope-walls --hayman`, 17 October 2026):

| Wall | Charge | One-way SDOF | Measured | SDOF / measured |
|---|---|---|---|---|
| WML6 (D4) | 6 kg | 22.4 mm, 2.6°, heavy | 15.6 mm, 1.8°, moderate | 1.44 |
| WML12 | 12 kg | 70.8 mm, 8.1°, hazardous | 37.0 mm, 4.2°, heavy | 1.91 |
| WML30 | 30 kg | 16.6°, failed | blew out, the bars ruptured | |
| WMH6 (D7) | 6 kg | 16.9 mm, 1.9°, moderate | 14.6 mm, 1.7°, superficial | 1.16 |
| WMH12 | 12 kg | 23.9 mm, 2.7°, heavy | 18.1 mm, 2.1°, moderate | 1.32 |
| WMH30 | 30 kg | 73.4 mm, 8.4°, hazardous | 50.8 mm, 5.8°, heavy | 1.44 |

The strip bends 1.16 to 1.91 times as far as the walls did, a level worse on four of the five that
stood and failed where WML30 blew out: the safe side throughout, as UFC's far-range strengths with
no hardening and no strain rate in the bars would give against bars that harden and strengthen at
these rates (Hayman's own nonlinear SDOF, with strain rate, came within 4–6% at 6 kg, 11% and 79%
high at 12 kg, and about twice the measured at 30 kg). The loads are the gauges' Friedlander fits, which the thesis's two tables give
differently in places, and the walls' density is assumed.

## Slabs held on their edges

The validation record's measured slabs are panels held on their edges: the contest slab and Reynolds's
six in the blast load simulator and Wu's and Mendonça's on two opposite edges (one-way strips), and
Wang's clamped all round (a two-way panel). `blastbench envelope-slabs` judges each with its edges
simply supported and fixed, built as tested (its bars' area and depth, its concrete's and bars'
strengths), driven by the measured load where the record has one (the contest slab's record, and
its lower shot at 0.764 of it; Reynolds's digitised traces) and otherwise by the model's own air load
on the slab as a rigid envelope in its test's scene, the recommended air on 12.5 or 25 mm cells
(17 October 2026). Peak deflection at the middle, mm, on the balloon start the table was first run
on. On the mapped start (19 October 2026) the slabs under the model's air load take 0.5–3% more
peak and impulse and deflect 1–4% further, every level the same; those under a measured load do
not move:

| Slab | Load | Simply supported | Fixed | Measured | The detailed model |
|---|---|---|---|---|---|
| Contest slab | measured | 282 (2.59) | 8.6 | 109 | 113 |
| The same, lower shot | measured × 0.764 | 92 (1.27) | 2.3 | about 72 | 59 |
| HSCV1 / HSCV2 (4 in) | measured | 143 (1.45 / 1.25) | 2.7 | 98.8 / 114.3 | 94.2 / 94.2 |
| HSCV3 | measured | 61 (0.97) | 1.5 | 62.7 | 52.4 |
| HSCV4 (8 in) | measured | 334 (1.84) | 29 | 181.9 | 161 at a 15% rupture strain |
| HSCV5 / HSCV6 | measured | 116 / 164 (1.34 / 1.91) | 8.0 / 13.8 | 86.4 / 85.9 | 66.3 / 91.2 |
| Wu S5–S8 (one face) | the model's | 2.6, 4.3, 6.9, 12.7 (0.52–0.71) | 1.8–7.1 | 4.0, 8.2, 13.2, 18.0 | 2.1, 3.9, 7.4, 16.3 |
| Wu D5–D8 (both faces) | the model's | 2.7, 4.5, 8.5, 19.7 (0.45–1.42) | 1.4–10.9 | 4.1, 10.1, 12.0, 13.9 | 2.8, 3.9, 7.5, 16.4 |
| Wang A / B, clamped all round | the model's | 9.6 / 5.1 (0.49 / 0.36) | 4.7 / 1.6 | 19.7 / 14.1 | 3.1 / 2.8 clamped |
| Mendonça 2, 4, 5, 7, 9 | the model's | 4.2–4.9 | 3.1–3.9 | 20–38 (with the rig's motion) | about 4 at the first peak |
| Mendonça 1 / 10 | the model's | 17 (2.2°, heavy) / 7.8 (moderate) | 9.3 / 6.6 | both collapsed | both stand |
| Wu S5–S8 | the model's, equivalent | 4.6, 7.5, 13.5, 28.0 (0.91–1.56) | 2.3–15.3 | 4.0, 8.2, 13.2, 18.0 | |
| Wu D5–D8 | the model's, equivalent | 5.0, 9.6, 21.7, 49.5 (0.95–3.56) | 2.8–25.9 | 4.1, 10.1, 12.0, 13.9 | |
| Wang A / B | the model's, equivalent | 9.2 / 4.9 (0.47 / 0.35) | 4.5 / 1.5 | 19.7 / 14.1 | |
| Mendonça 2, 4, 5, 7, 9 | the model's, equivalent | 5.1–6.7 | 3.7–4.7 | 20–38 | |
| Mendonça 1 / 10 | the model's, equivalent | 23 (2.9°, heavy) / 11 (1.4°, moderate) | 12 / 8.1 | both collapsed | |

The rows marked *equivalent* (18 October 2026) take the model's load as the app now does, the
slab's faces weighted by its mechanism's shape ([equivalent uniform
loads](#envelope-components-and-their-pressure-histories)), each held all round as its component
is. A close-in charge loads a slab's middle most:
- Wu's slabs take 1.5–1.6 times the mean's impulse. One face's now reads 0.91–1.56 of measured
  instead of 0.52–0.71. With steel in both faces, the two largest charges read well over, D8 3.6
  times: the safe side.
- Wang's panels, loaded nearly evenly, read about 4% lower.
- Mendonça's standing slabs read a fifth to two fifths higher, still far under meters that carry
  the rig's motion. The two that collapsed are still left heavy and moderate.

The rows under measured loads do not use the recorder and are unchanged.

**Under the measured loads the measured peak lies between the bounds** on seven of the eight: the
simply supported strip, the right edges for the simulator's pin and roller, reads 0.97–2.59 of the
measured peak, the safe side except HSCV3's 0.97; the fixed one a sixth or less. The strip's far-range strengths are
elastic–perfectly plastic, where the contest slab's bars harden by 64% beyond yield; the record's
own SBEDS figure for the contest slab is 239 mm, as far over. **Under the model's own close-in
loads it reads low, as the detailed model does**: Wu's slabs at 0.45–1.42 simply supported, the
small charges furthest under; Wang's, the one panel clamped all round, at 0.36–0.49; Mendonça's
standing slabs about 4–5 mm where the meters, which the record finds carry the rig's motion, read
20–38, and the two that collapsed are left heavy and moderate, the unsafe side. Where the load is
measured the panel brackets the test; where it comes from the air close in, SDOF and the detailed
model err alike, which points at the load or the rig rather than at the panel.

## Venting: glazing that breaks in the air

`BlastSolver.configureEnvelopeVenting(objects:constructions:)`, after `configureEnvelopeComponents`, lets
envelopes' glazing break in the air (stage 3c of envelope damage). In the app it is the default
since 17 October 2026 ("Vent broken glazing", below), with the one-way fill where it cannot run.

- **Breaking.** Each pane's glass is the one-way model's single degree of freedom
  (`EnvelopePanel.largeDeflectionGlass`, from its building's construction), stepped on the GPU with
  the air: every step, from the pane's own net pressure in the component recorder (outer less
  inner), by velocity Verlet at a 200th of the shortest period its stiffening backbone reaches, as
  `SDOFSystem.response` takes it, its backbone and stress read from a table of its points; it
  breaks when Brown's integral of its stress reaches 60 s, or when it deflects ten thicknesses. On
  the same load it breaks within 0.3 ms of the one-way model (`EnvelopeVentingTests`).
- **Opening.** After the step it breaks in, its cells (`paneCells`) leave the mask and hold the still
  air, as a cell under glass has from the start: the pane's volume of air at rest at ambient, the
  flow's own mass, momentum and energy untouched. The tiles round them wake, and the blast flows in.
  A restart closes the panes again.
- **Inside.** Each building's interior is the air its walls, roof and closed openings enclose (the
  cells not reached from outside its bounds, its openings and panes taken as closed), split into
  rooms, its connected parts. Once a pane of the building has broken, each room's mean
  overpressure is read every step, and its peak and positive impulse kept
  (`envelopeVentingSnapshot()`).
- **Refined air.** A refined level's patches take their outline from the blocks, so a broken pane's
  finer cells open too: those under its coarse cells in the patches placed (`refineOpenPanes`), and
  in patches placed later each fine cell whose coarse cell is a broken pane's is air whatever block
  holds it (`refineFill`, looking the cell up in the panes' cells sorted by cell). Glass gone as
  the shock arrives lets in what the same window open from the start does, within 10% at both
  gauges inside, uniform and once and twice refined, cut in its opening or set in its wall
  (`EnvelopeVentingTests`).
- **Walls, roofs and slabs that fail** (since 17 October 2026). Each takes the single degrees of
  freedom the one-way damage judges it by (`EnvelopeWallFailure`: a panel's or one-way strip's
  fixed and simply supported bounds, a freestanding wall's cantilever both ways), stepped on the GPU
  with the air from its own net pressure as `SDOFSystem.response` steps them, permanent set and
  rebound included. When its damage is failed (concrete past 10° once yielded, masonry with no
  resistance left; a panel's either bound, a cantilever's the way its load has pushed harder so
  far, as `cantileverLoad` turns it) its cells open as a pane's do, its panes with it, and the
  damage takes it as failed then. A brick wall falls in the air within 0.5 ms of its one-way model on
  its own load (`EnvelopeVentingTests`). Façade strips, a solid block's faces with nothing behind,
  do not open.
- **Holes through walls** (since 17 October 2026). A cased charge's fragments, flown before the
  run in still air as for the panes they hole (`FragmentCloud.envelopeHoles`), perforate walls,
  roofs and slabs by the penetration methods (fragments.md); each perforation is a hole of the
  fragment's presented area, times the real fragments it stands for, for want of a cited hole size
  (UFC 3-340-02 §4-60.1 describes craters wider than the fragment but gives no size), so the open
  area is a lower bound. A hole goes through the component it strikes as the column of its cells
  there (`BlastSolver.setEnvelopeWallHoles`); a column opens on the run's clock when its holes fill
  half its face, and a hole larger than that opens every column whose centre lies within its
  radius. A finer model would pass the flow through a cell's holed share as an aperture, as cut
  cells and the congestion model's open faces do; the cells are solid in the mask, so it is not yet
  done.
- **Breaches** (`BlastSolver.setEnvelopeCloseIn`, `UFCSpallBreach`). Each concrete wall, roof and
  slab is judged column by column across its face by UFC 3-340-02 §4-55's threshold spall and
  breach curves (equations 4-178 and 4-179, the spall parameter of 4-180a or, touching the charge,
  4-180b, with the casing's weight), at the range from the charge's centre to the column's middle;
  the columns past the breach threshold open when the blast reaches them (Kingery–Bulmash's
  arrival there). Spalling, which does not go through, opens nothing; the damage shows each
  component spalled or breached. The breach curve is Figure 4-65a's within 4% for Ψ of 1.8 to 14
  (`UFCSpallBreachTests`); on Hupfauf's eight contact slabs it breaches all four that breached and
  two of the four that held, as the upper bound to the tests' breaches it is.
  Checked (`scenebench venting-checks --case cased`, `--case references-fragments`, 0.25 m, 17
  October 2026): 20 kg in a 20 kg steel case 4 m off a 0.2 m concrete box perforates its wall 4
  times, 16 cm² in all, a fortieth of a cell's face, and opens nothing (UFC 3-340-02's leakage
  through 16 cm² into its 121 m³ would be about 10 Pa); 1 m off, bare, the wall spalls, and cased
  it is breached (the casing lowers the spall parameter): 166 columns open from 0.2 ms and the
  inside reaches 89 kPa. The breach patch is wherever the curve says breach, so it bounds the
  hole's extent from above. On the damage references' isolated buildings cased one to one,
  fragments perforate the concrete 11 times at 50 kg and 101 at 200 kg, open nothing, and the
  inside is as without them.
- **Gravity.** An opened cell holds the background at rest at its height, and a room's mean is of
  its cells' overpressure against the ambient pressure at theirs; the pane breaks and the room
  fills as without gravity, within 0.3 ms and 10%. Map buildings are solid blocks without glazing,
  so nothing in them vents.

Against the [damage references](#damage-references) (`scenebench envelope-damage
--representations=vented`, the same scenes as the envelope twins with venting on; 17 October 2026),
the isolated glazed building's inside, peak overpressure and positive impulse:

| Charge | Detailed, gauge | Vented, gauge | Vented, room mean | One-way fill |
| ---: | --- | --- | --- | --- |
| 10 kg | 1.0 kPa, 85 Pa s | 2.1 kPa, 66 Pa s | 1.7 kPa, 62 Pa s | 0.9 kPa |
| 50 kg | 2.6 kPa, 51 Pa s | 9.2 kPa, 187 Pa s | 3.9 kPa, 166 Pa s | 4.1 kPa |
| 200 kg | 11.0 kPa, 202 Pa s | 29.9 kPa, 449 Pa s | 10.4 kPa, 300 Pa s | 9.1 kPa |
| 500 kg | 22.4 kPa, 476 Pa s | 70.1 kPa, 1107 Pa s | 27.5 kPa, 994 Pa s | 16.7 kPa |

- **The panes break when the detailed ones do**, a little later: at 50 kg at 13.2, 15.4, 30.8 and
  46.8 ms against 12.6, 14.7, 28.7 and 34.9 ms, and as near at 10 to 500 kg.
- **The room's mean peak is 0.94 to 1.66 times the detailed gauge's**, as near as the one-way fill
  (0.75 to 1.60), as both open the whole window when its glass breaks; its impulse 0.73 to 3.2 times.
- **At the gauge it is 2.1 to 3.5 times the detailed building's** (2.4 to 3.6 times for the street's
  front buildings at 10 and 50 kg, and 2 and 13 times for its back ones, whose detailed panes broke
  late or not at all), as the shock that comes through the window crosses the room: at 200 kg the
  vented inside's peak is near 30 kPa where the detailed one rises slowly to 5.6 kPa by 17 ms.
- **The detailed buildings' glass does not clear its window**: a broken pane's shell elements fail
  one by one, 11 to 73% of them at 10 to 50 kg, and what is left stands in the opening; even at 200
  to 500 kg, where every element fails, the inside fills slowly. Annealed glass shatters and its
  fragments fly in, so for the inside through broken glazing these references are a lower bound,
  and they cannot tell venting from the one-way fill. UFC 3-340-02's loads through openings
  (§2-15) can, for its own case (below).

**Cost** (`scenebench envelope-venting --rounds 5 --charge 50`, against the component histories
alone, the Mac shared with other work): the street's four glazed buildings (all 16 panes broken)
1.03 times the wall time, 64 glazed buildings (18 of 256 broken) 1.07; most of it is the air the
blast now reaches inside, which is swept and recorded. The panes cost a thread each a step, the
rooms a threadgroup each once their building has opened, dispatched indirectly.

**Against UFC 3-340-02** ([validation](validation.md#inside-buildings-against-ufc-3-340-02s-loads-through-openings)):
in its own case, a rigid box struck head-on through an open front window (14 and 23% of the wall,
2 to 16 psi), the air, as venting leaves it once the glass has gone, puts 0.74 to 1.22 of the UFC's
load on the back wall and 0.31 to 0.67 of it on the side walls and the front's inside. The one-way
fill is the UFC's own method for vents too small for a shock to form inside (0.95 to 1.35 times
its leakage fill) and gives 0.15 to 0.42 of the UFC's back-wall load. So for the walls loaded
from inside, venting is the nearer of the two by a factor of 3 to 6; for the room's mean pressure
through a window the UFC has no number.

**In the app.** "Vent broken glazing", in the Run tab under the charge, for scenes with glazed
envelopes, structures beside them or not, refined or not; on by default since 17 October 2026.
A run that cannot vent takes the one-way fill, and the damage section says why. It is saved in the project as
`ventsGlazing` only when on and venting can run, so a run saved before then, whose file has no
key, keeps its fill and its fingerprint, and a project glazed before opens with venting off until
it is turned on; a project without glazing opens with it on, for glazing added later. With it on, each building's panes break when the air's did (their histories up to then
are their loads; after, their faces are the open window's), the walls' inner sides carry what
the air brings in, and the inside is the worst room's mean (`EnvelopeBuildingDamage.vented`,
"the air's" in the sidebar, "(vented)" in headless summaries). The surface exposure leaves the
panes' faces out once open. The standing adds "Glazing vented in the air", which keeps the inside
illustrative.

**Checks of the default** (`scenebench venting-checks`, 17 October 2026, 0.25 m air, the Mac shared):

- **The damage references' glazed street, 50 kg**: every one of the 16 panes breaks at the same time
  vented as with the fill (13.2 ms in front, 36.2–36.3 ms behind); the inside is 3.88 and 2.73 kPa
  (101 and 65 Pa s) where the fill gives 4.12 and 2.93 kPa (54 and 60 Pa s); the walls' levels do
  not move. With the shocks sharpened (refined once by 2), the panes break within 0.1 ms of the
  uniform run's and the inside is 3.69 and 2.45 kPa, 0.90–0.95 of the uniform vented, for 1.08
  times the refined fill's wall time.
- **The damage references** (`scenebench envelope-damage --representations=vented`, isolated and
  street, 10–500 kg; outputs in `$BOMBCAD_DATA/envelope-damage/vented/`): the same
  panes' times and inside gauges as the vented runs in the table above, to the printed digit, on
  today's recorder; at 200 and 500 kg on the street the front buildings' gauges read 29.7–29.9 and
  67.6–70.2 kPa and the back ones' 7.3–8.0 and 14.3–15.3.
- **The office tower preset's two glazed neighbours**, beside the detailed tower, 1,000 kg at the
  kerb, 0.12 s: all 80 panes break at the same times either way (from 9.2 and 9.7 ms); the inside
  is 31.9 and 30.0 kPa vented against the fill's 28.2 and 27.2, and the worst wall is hazardous
  rather than failed, as the air let in pushes back on the walls from inside, which the fill
  never does. The run took 254 s against the fill's 273.

**Walls that fail, on the damage references** (`scenebench envelope-damage --walls=rc,glass
--charges=200,500 --representations=vented`, 17 October 2026; outputs in
`$BOMBCAD_DATA/envelope-damage/vented-walls/`): with concrete walls, at 200 kg no
wall fails one way and the inside stays at ambient, where the detailed building's rises to 1.6 kPa
as its walls crack; at 500 kg the wall facing the charge fails in the air at 54.3 ms and the
inside reads 3.2 kPa at the gauge, 2.8 kPa as the room's mean, against the detailed building's 6.5
kPa, and the street's two front buildings' facing walls at 53.8 ms (gauges 6.7 and 6.8 kPa). The
one-way fill sees none of it: no pane, no inside. The glazed buildings change only at 500 kg,
where the isolated one's facing wall also falls, at 99.2 ms, after its panes. The office preset's
neighbours, whose worst wall is hazardous with venting, are as before.

It became the default on the user's choice (17 October 2026), on UFC 3-340-02's evidence: the
walls inside 0.31–1.22 of the UFC's loads with venting, 0.15–0.42 with the fill. The standing's
band for the inside follows whichever ran. Its one independent check is still a design method for a
rigid box struck head-on, with windows clear of glass; real glazing fails over a millisecond or
more and its fragments fly in, which neither model has. Measured rooms behind breaking windows
would settle it.

## Laminated glass

The structure model meshes laminated panes as shells by the same data
([laminated glass](shell-model.md#laminated-glass)).

Since 17 October 2026 a construction can glaze its windows with laminated glass
(`EnvelopeConstruction.laminate`, a `LaminatedGlass`: two plies, a PVB or ionoplast interlayer, and
what its frame holds). Annealed stays the default. `LaminatedGlass.facade` is 6 mm + 1.52 mm PVB +
6 mm in structural silicone with a 20 mm bite.

**The model** (`EnvelopePanel.laminatedGlass`, `SDOFSystem.Membrane`):

- **Before it cracks**, the pane is the annealed model, Moore's plate at the plies'
  Wölfel–Bennison effective thicknesses: for deflection, and for the stress in the more stressed ply.
  These are ASTM E1300's for laminated glass, with the interlayer's shear modulus taken at 1 ms
  (64 MPa for PVB from Hooper's Prony series, 140 MPa for ionoplast). It cracks as annealed glass
  breaks, by Brown's integral to E1300's median strength.
- **Once cracked**, the plies carry nothing in bending. The interlayer holds the fragments and
  carries the load as a membrane at the cracked laminate's plateau tension: p = k T x / a², with
  k from Poisson's solution for a uniformly tensioned rectangle (13.6 square, 8 for a strip).
  The tension T is Hooper's measured plateau stress for random cracks, σ = m log₁₀ ε̇ + σ₀, at
  10 s⁻¹, times the interlayer's thickness. That is 24 kN/m for 1.52 mm PVB; ionoplast is taken at
  its yield, 47 MPa.
- **It tears** when the membrane's average strain, (8/3)(x/a)², reaches the cracked laminate's
  failure strain. For PVB this is Hooper's: about 150% for 1.52 and 2.28 mm, 20% for 0.76 mm,
  10% for 0.38 mm. For ionoplast it is 120%.
- **It pulls out** when the tension at the edge, building up to T by a deflection of 6.7% of the span
  (where the membrane strain reaches 1.2%, Hooper's cracked-laminate yield strain), passes what the frame holds. Structural silicone holds 1.1 MPa
  over its bite, the strength Hooper recommends designing to; a deep clamp (nil) holds.
- **Hazard.** A pane cracked and held is GSA's condition 2 (ASTM F1642: no hazard). A torn or
  pulled-out pane is thrown whole, as an annealed one is.
- **Not modelled.** Venting leaves laminated panes shut in the air: the GPU stepper has no
  membrane, and they open only by the one-way fill.

**Against measurement** (`LaminatedGlassTests`). The sources are open, and their numbers are
transcribed in the test.

| Data | Panes | Result |
| --- | --- | --- |
| Osnes, Holmen, Hopperstad and Børvik, *IJIE* 132 (2019), SIMLab shock tube | 15 panes of 3.8/1.52/3.8 mm, 0.3 m square, clamped on neoprene, 168–259 kPa | At E1300's median every pane cracks, the eight that held too. Bisecting each shot for the strength at which it just holds puts the glass of the held panes above 66.8 MPa (60 s), and that of the cracked ones up to 79.3 MPa: 1.55–1.85 times E1300's 42.9 MPa. At 69 MPa, 14 of 15 sort as measured (C-01 held and C-02 cracked on near-identical loads); they crack at 0.87–1.04 ms (measured 0.42–1.08), go 0.67–0.89 times as far as measured once cracked, and none tears (none did). |
| Zhang, Hao and Wang, *IJIE* 78 (2015), field tests | 5 panes, 1.5 × 1.2 m, clamped in steel frames, 10 kg TNT at 9–12.3 m | All crack and are held, going 1.16–1.71 times the measured 220–326 mm. Morison's model gave 1.13–1.39, UFC's 0.66–0.76. Two panes left their frames (one partly, one on the rebound), which a clamped edge here cannot. One tore a little at 0.23 of its span. |
| Hooper, PhD thesis (Imperial, 2011), Spadeadam | 8 panes, 1.5 × 1.2 to 3.6 × 2.0 m, structural silicone, 15–500 kg | All crack. The seven 1.52 mm panes pull out, as all did, at 22–33 m/s (measured peak speeds 17–29), but at 73–122 mm where the joints held to 140–209 mm, and on the way in where three tests' panes failed on the rebound. The 0.76 mm pane tears at 17 ms and 466 mm; the test's tore at every edge by 8.5 ms. |

What this says:

- **New glass is stronger than E1300's median.** E1300's flaw constants describe weathered glass
  in service, which is what buildings hold, so they stay the default. A test's new panes can be
  given their own strength (`sixtySecondStrength`). Osnes et al.'s own model used 90 MPa as an
  instantaneous fracture stress (their stochastic model predicted 55–120 MPa).
- **Once cracked, the pane is held about as far as measured** on small clamped panes (a little
  short), and too far on large framed ones. The membrane at a single plateau tension has no
  strain hardening, and no relief of the load as the pane moves away from it. At 20–30 m/s that
  relief is a sizeable share of the reflected pressure on a large pane, and nothing here models it.
- **Whether the pane is lost** turns on its frame, as the tests found: silicone bites are lost at
  Hooper's design strength, clamps hold. The edge tension builds faster here than in his panes,
  so pull-out comes early.
- **Tearing is the weakest part.** An average-strain criterion reads the tears at the edges late.
  Hooper's 0.76 mm pane tore at about 0.11 of its span; Zhang's 1.52 mm one began at 0.23;
  Osnes's held at 0.4. No single span ratio fits all three.
- **An edge test from the transverse wave was tried and not adopted** (19 October 2026). Once the
  glass cracks, a kink runs in from each held edge at c = √(T / ρA) (Hooper measured 15–37 m/s
  after cracking, Table 3.10), and the strip behind it meets the frame at atan(v / c), stretched by
  √(1 + (v / c)²) − 1. Tearing the strip at the interlayer's failure strain left every 1.52 mm pane
  as it was (it needs v / c above 2.3), but tore Hooper's 0.76 mm pane the moment it cracked, at
  2.9 ms and 21 m/s, against 8.5 ms and 31 m/s measured: three times early where the average
  strain was twice late. The single degree of freedom carries the bending pane's speed into the
  crack, and the formula then gives 72% at the edge where Hooper's image correlation read 13% as
  that pane tore, and 15% held by the 1.52 mm ones (§3.4). The peak speed behind his v / c ≈ 2 for
  that test came after it tore. Fitting the threshold to the one pane that tore at its edges would
  be tuning. A founded edge model needs the bridging ligament: Hooper's single-crack tests (Table
  5.3) show its strain rising past 150% at 8 mm (0.38 mm PVB) and 24 mm (0.76 mm) of opening at
  0.1 m/s, held back by the interlayer delaminating from the fragments, faster for thick sheets. That
  wants the crack's opening at the frame, which the shells give and the single degree of freedom
  does not; the shells (meshed panes) let the large panes go on cracking too. Left until more
  blast tests on thin interlayers tear at their edges.

The standing is an approximation, with the evidence above in its line.

### Glass falling from overhead

Roof panes and skylights were not graded before. Since 17 October 2026 each gets an
`OverheadGlassHazard`, and the building's line gives its worst one (`worstOverhead`, by energy over
the floor).

- **When the pane leaves its frame**, it falls from where it was to the building's lowest point,
  taken as the floor below, without drag. It starts with its downward speed on going, plus what
  the load gives it afterwards, as `GlazingHazard` does for a window.
- **The output.** Its drop, its speed striking the floor, the mass that falls, and its energy
  over the pane's area (J/m²).
- **Graded** against the fragment criteria (`HazardCriteria`): 79 J hazardous, 14.9 J injurious.
  - Laminated glass that cracks and stays is held.
  - Laminated glass that leaves its frame falls whole, its interlayer still holding its glass. Its
    energy is the pane's, far past 79 J from any height: a 1.2 × 1.5 m pane of 6 + 1.52 + 6 mm
    from 8 m strikes with 31 kJ.
  - Annealed glass falls in shards whose sizes no open source found gives (Fletcher, Richmond and
    Yelverton's 1980 measurements could not be reached). So the line gives the side of the square
    shard, of the glass's thickness, that strikes with 79 J and with 14.9 J: 184 and 80 mm for
    6 mm glass striking at 18 m/s after an 8 m drop. The pane counts as hazardous when a shard that size
    fits in it.
- **Not modelled.** No falling test is compared. The criteria are for fragments striking a
  person, not glass landing on one. CWCT's guidance (TU10) notes that toughened glass falls in
  clumps of up to 250 mm and 2 kg. Toughened glass is not modelled.

**A ContinuumKit candidate.** The cracked-laminate membrane (Hooper's plateau tension, Poisson's
shape factor, the failure-strain tear) is general and does not depend on BombCAD. Edgerton's
glass impacts could use it once its edge tearing is better founded.

## Security film

A construction can put security (anti-shatter) film on its monolithic panes
(`EnvelopeConstruction.film`, `SecurityFilm`), and its glass can be toughened
(`EnvelopeConstruction.glassToughened`). Both are set in the app's construction editor, as is
whether the glass is as designed (weathered, E1300's strength, the default) or new or tested,
1.55 times as strong (`EnvelopeConstruction.glassCondition`; [glass strength](glass-strength.md)). The
film is polyester, 4–14 mil (0.1–0.36 mm), bonded to the pane's inner face. It is the retrofit
the [protective design](protective-design.md) prototype found cheapest.

**The model** (`EnvelopePanel.filmedGlass`), on the laminated pane's framework:

- **Before the glass cracks**, the bare pane on Moore's large-deflection plate and E1300's flaw
  model, the film adding only its mass. Toughened glass breaks at four times annealed glass's
  strength, E1300's glass type factor under a short load.
- **Once it cracks**, the film holds the fragments and carries the load as a membrane at its
  yield, 103 MPa times its thickness: 21 kN/m for 8 mil. The values are 3M Ultra S800's (product
  bulletin, 2021; technical data sheet, 2025, ASTM D882): yield 103 MPa, modulus 3.59 GPa,
  135% at break. Mattei, Cozzarini and Bedon measured 3.31 GPa on another film (*Symmetry* 14,
  2022, 162). It tears when its average strain reaches its strain at break.
- **Its edges**, by how it is held there (`SecurityFilm.Anchorage`):

| Anchorage | The model | Why |
|---|---|---|
| Wet glazed (a silicone bead from film to frame) | Holds the film's tension | 20 of 22 wet-glazed panes stayed where their film had yielded. Hooper's joints for laminated glass, 1.11 MPa at 0.1 m/s over the bead's 13 mm, would hold 14 kN/m and let 6 and 8 mil film go. |
| Mechanical (a batten or gasketed profile screwed through) | 7.3 kN/m, unless a product's tested capacity is given (`anchorageCapacity`) | The lower end of Madico's FrameGard claim, 500–800 lb per foot; no open test of a capacity. 6 and 8 mil film carry more, so they pull out once they yield. |
| Daylight (film short of the frame) | Held while pushed in, gone once it moves back out | Nothing holds its edges. In 21 of the 22 open tests its sheet was not thrown in; it tore round its edges and fell or was drawn outward ("ejected to exterior"). |

- **Hazard.** A filmed pane that leaves its frame goes whole, as a laminated one does, and is
  graded by where it lands (`GlazingHazard`). Thrown outward, it lands at the window: condition
  3a. Filmed and laminated panes stay shut in the air when they go, as [venting](#venting-glazing-that-breaks-in-the-air)
  takes laminated glass. Toughened glass, filmed or not, is not vented either. Thrown, it is 8 mm
  dice (EN 12150-1's fragmentation count).

**Against the open tests** (`SecurityFilmTests`). Film makers post the GSA-TS01 and ASTM F1642
reports of their products: Intertek-ATI's shock tube and arena for 3M (2014–15), ATI's arena for
Solar Gard (2010, 2016) and ARA's arena at the DTRA Chestnut site for MSC (2000). They give 67
tests of filmed 1/4" monolithic panes, 0.9 × 1.2 m to 1.2 × 1.6 m, at 4.3–11.2 psi (30–77 kPa)
and 25.6–63 psi·ms (176–434 kPa·ms). Each gives its measured reflected peak and impulse, and the
condition and the tears and pull-outs seen. None gives a deflection or a speed.

| Anchorage | Tests | As graded | Model better | Model worse |
|---|---|---|---|---|
| Wet glazed | 24 | 18 | 6 | 0 |
| Daylight | 17 | 0 | 16 | 1 |
| Mechanical | 26 | 4 | 0 | 22 |

What this says:

- **Wet glazing holds, as tested.** The model holds every pane (condition 2). Six tests were
  graded worse, with tears of up to 44 inches along an edge or part of an edge pulled out. One
  shock-tube pane was graded 5 with no tear or pull-out recorded. The model never grades a pane
  worse than its test did.
- **Daylight film is graded one class too lightly.** Its sheets did not come in, but their loose fragments
  reached 1–3 m (3b) where the model has 3a, at the window. The toughened pane at 11 psi runs
  past the end of Moore's curves, ten thicknesses, unbroken, and is lost there (5); the test's
  broke (3b).
- **Mechanical attachment is judged on a vendor's number, on the cautious side.** The tests are
  mixed:
  - 3M's gasketed profile held small panes (8 of 12 graded 2) and lost large ones (3 of 4 graded
    5);
  - a screwed batten held its film (ARA);
  - a flexible profile let go round its perimeter (Solar Gard).

  A product's tested capacity can be given. The vendor's own figure is below what 6 and 8 mil
  film carries at its yield, so every such pane pulls out, and is graded 5.
- **Not modelled:**
  - the film's tearing at the edges and corners, which most tests saw in an inch or two and
    some along a whole edge;
  - the film's hardening beyond its yield, to 207–227 MPa at break;
  - its rate dependence (no open high-rate data for oriented PET film);
  - ageing, which Mattei et al. found weakens its adhesion;
  - film on insulating units (the reports' IGU tests are left out).

The standing is an approximation, with these comparisons in its line.

## Polyurea liners on masonry

A construction can line its unreinforced masonry walls with spray-on polyurea
(`EnvelopeConstruction.wallLiner`, `WallLiner`), set in the construction editor. The polyurea is
sprayed on the inside face and lapped onto the supports. It was developed by the US Air Force
Research Laboratory (Knox et al., 2000; Davidson et al., 2004).

**The model** (`SDOFSystem.lined`): the wall's own one-way system, with the liner's membrane
added to its backbone. This follows Ciornei's (MASc, University of Ottawa, 2012, §4.2.3.2):

- The liner takes the arc of a parabola over the span.
- Its stretch is taken up over a tenth of the span, where it has come away from the cracked
  masonry.
- At its stress, it pulls on the supports at atan(4Δ/h).
- It tears at its strain at break, and the wall is lost.

Line-X, as Ciornei's: E 386 MPa, 14 MPa, 82% at break. A lined wall is heavy once its masonry
cracks, and failed once its liner tears; until then its debris is held. Freestanding walls
and roofs are judged without it.

**Against the open tests** (`WallLinerTests`). Ciornei's 2 × 2 m walls of 90 mm hollow block
(140 kg/m²) spanned up between steel supports in the University of Ottawa's shock tube:
- URM-1 bare;
- URM-2 with 3 mm of polyurea;
- each shot in turn, with its reflected peak and impulse and the largest deflection.

Each shot is run from the wall as built.

| Wall | Shots | Measured | Model |
|---|---|---|---|
| Bare | 6–31 kPa, 53–265 kPa·ms | 9, 24, 56 mm, then collapse | 16 mm, then lost from the second shot |
| Lined, small shots | 9–46 kPa, 68–434 kPa·ms | 2–69 mm | 26–147 mm |
| Lined, past the thickness | 54 and 84 kPa, 483 and 597 kPa·ms | 88 and 159 mm (the liner debonding, then tearing) | 1.84 and 1.26 times as far |
| Lined, last shot | 78 kPa, 723 kPa·ms | tore through at 254 mm | holds at 246 mm; it tears at about 350 mm |

What this says:

- **The test walls arched; this model's masonry does not.** Their top gap was filled, so arching
  carried the small shots. Here the bare wall is lost on the second shot, where the test's held
  to its fourth, and the lined wall goes several times as far under small shots. Masonry built
  tight to its frame is stronger than the envelope takes it, lined or not.
- **Past the masonry's thickness, the liner carries the wall** to within twice the measured
  deflection.
- **Its tear is late.** The test's liner debonded at about 5° and tore from 9°, and the wall
  failed at 14.5° after nine shots. The model's liner tears only at its full strain at break over
  Ciornei's strained length, about 19°.
- **One wall.** Ezekiel's six walls (PhD, Ottawa, 2025) carry a stainless mesh under 6 mm of
  polyurea, a different system, not modelled.
- **Not founded, so not offered:**
  - FRP sheets: Carney and Myers's open tests give damage levels only.
  - Steel-stud liners and geotextile catch systems: abstracts only.

  Their tests are in paywalled journals and DTIC reports that could not be read.

The standing is illustrative: one lined wall.

## Arching between returns

An option, off by default: a construction's unreinforced masonry walls arch between their returns
(`EnvelopeConstruction.masonryArching`, "Arching between returns" in the construction editor),
emmettl/bombcad-work#57, 20 October 2026. It was built because the detailed shells of the
[terraced row](validation.md#solid-one-brick-walls-20-october-2026) arch between their party
walls and keep solid one-brick fronts standing, where the envelope's masonry, which does not arch,
graded them fallen to 26 m.

**The law** (`EnvelopePanel.arching`): three hinges, at the returns and the middle, each pressing a
thrust block of 0.85 f_m half the thickness deep, resist q(x) = 1.7 f_m (t − x)² / L² at a
deflection x of the middle between rigid abutments, falling to nothing at the thickness (after
McDowell, McKee and Sevin, *Journal of the Structural Division* 82, 1956). The thrust grows only
as the blocks shorten. So from the wall's own cracking the resistance rises straight to the curve
at x_p = (0.85 f_m / E) L² / (2 t), where struts half the thickness deep have shortened by the
masonry's strain at that stress (at most half the thickness), and then follows it down. The wall
takes the larger of this and its own backbone. With the model's masonry (8 MPa, 6 GPa) a 215 mm
wall 5 m between returns peaks at 13 kPa, 66 mm in; 6 m wide, at 5.5 kPa, 95 mm in. The arch
needs abutments that do not give: a terrace's neighbours balance its thrust at each party wall,
and a building's corners and cross walls are taken to.

**Where it applies:**
- A wall held at both upright edges (`EnvelopeComponentLoad.archingSpan`): across its width, no
  more than 6 m (`largestSpan`).
- A storey of a wall that no floor holds, on its foot and between its returns, which the envelope
  would otherwise judge as a freestanding cantilever: spanning across between the returns instead
  (`heldAcross`).
- **Not** a block's façade strips (map buildings): their sides' holding is only the panel's
  assumption and their openings are unknown, and arched (as first built) they took nearly all of
  Beirut's failing stone walls away (below). Nor walls standing free with free sides, walls with
  an upright edge free, roofs, slabs or other constructions. Their results are the same, bit for bit, whether it is on or off
  (`MasonryArchingTests`). Wall failure in the air's venting (`EnvelopeWallFailure`) judges the
  same way.

**Judged (20 October 2026), against the option off:**

| Comparison | Off | On |
|---|---|---|
| Terraced row's solid 215 mm front against the shells, 96 kg (`blastbench envelope-terrace`) | fallen at every distance to 23 m (and to 26 m) | fallen to 13.9 m; cracked and standing from 16.9 m (20 m for 120 kg, 13.9 m upper storey for 72 kg). The shells: 65% of the front down at 10.8 m, 34% at 13.9 m, 14% at 16.9 m and 5% at 23 m |
| Terraced row's cavity leaf (102.5 mm), alone or sharing the load | fallen to 23 m | fallen to 23 m, as the shells' |
| The damage references' brick walls, SDOF over detailed rotation (14 past 0.1°, `scenebench envelope-sdof --arching`) | median 1.10 (0.82–2.54) | median 1.06 (0.79–1.30): the 50 kg facing wall from 2.54 to 1.30 |
| Keys's freestanding brick walls and Alsubaei's walls (`blastbench envelope-walls --from … --arching`) | as [above](#freestanding-walls) | identical: freestanding, so not arched |
| Beirut's buildings as 0.5 m stone, the walls' chances and emmettl/bombcad-work#19's band test (`scenebench wall-calibrate --walls stone --bands … --arching`) | heavy or worse (cracked) as before | the same: arching acts after cracking, and the map's façade strips do not arch. Arched as first built, façades included, the counts were the same too, but the buildings with a wall fallen within 1.32 km went from 20 and 65 to 1 and 2 of 2,053 at 0.5 and 0.7 kt (510 to 11 at 1.5 kt), where GEER found 7 of 13 sandstone houses at 0.5–0.75 km partly collapsed and the envelope already finds too few ([Beirut](validation.md#a-district-beirut-2020)) |

**Its standing** is illustrative ("Masonry arching between returns"): the detailed shells
arch as the theory says, but no arching wall has been compared under a blast on its own. **The
user decided on 21 October 2026 to keep it optional, off by default** (emmettl/bombcad-work#57).

## Damage for envelope buildings: built

Envelopes make district-scale scenes possible: the air is cheap at that scale (a 3.3 km domain of
145 million cells ran a 500 t burst in 137 s on an unloaded M4 Max; see
[large scenes](large-scenes.md)), but a scene holds at most 16 deformable bodies. Every other
building is a rigid, exposure-only envelope. The plan was a cheaper damage model for those, from
the loads already recorded on their faces, one way, with the air still seeing a rigid building.
That model is now built: each wall panel, roof and pane is a single degree of freedom after UFC
3-340-02 and the PDC's SBEDS, driven by its own pressure history
([one-way damage](#one-way-damage-single-degree-of-freedom), with
[freestanding walls](#freestanding-walls), [one-way walls](#one-way-walls) and
[slabs held on their edges](#slabs-held-on-their-edges)). It is judged as the run goes, in the app
and headless.

The four questions set before building it, and where each is answered:

1. **Its error against the detailed model.** The [damage references](#damage-references) run the
   same layouts with the detailed buildings free, and
   [one-way damage](#one-way-damage-single-degree-of-freedom) sets each component against them:
   the same 45 panes break, concrete walls' rotation lies between the fixed and simply supported
   bounds, and brick walls come in at a median 1.10.
2. **Its error against measurement.** Window glass breaks at 0.82–1.07 of Monk and Clubley's
   measured times ([window glass](validation.md#window-glass)). Six of seven freestanding walls'
   outcomes are as measured, after Alsubaei and Keys ([freestanding walls](#freestanding-walls)).
   Hayman's one-way walls come out 1.16 to 1.91 times as far ([one-way walls](#one-way-walls)).
3. **The error from not venting.** A one-way fill through the broken panes gives the inside 0.75–1.60
   times the detailed buildings' peaks, and 0.94–1.27 times UFC 3-340-02's leakage fill on the same
   openings, but cannot see a breached concrete wall
   ([one-way damage](#one-way-damage-single-degree-of-freedom),
   [UFC comparison](validation.md#inside-buildings-against-ufc-3-340-02s-loads-through-openings)). So
   since 17 October 2026 the air itself comes in through broken glazing by default
   ([venting](#venting-glazing-that-breaks-in-the-air)): through an open window it puts 0.31–1.22 of
   the UFC's loads on the walls inside (0.74–1.22 on the wall behind), where the fill, which stands
   in where venting cannot run, gives 0.15–0.42.
4. **Its cost per building against the air's.** Under 1 ms a building, against 14–35 s for a
   detailed one beside 10–15 s of air
   ([one-way damage](#one-way-damage-single-degree-of-freedom)). The pressure histories it reads
   cost 0.37 MB for a street's four buildings and 4.4 MB for 64
   ([envelope components](#envelope-components-and-their-pressure-histories)).

Its standing is an approximation for glass and concrete panels, and illustrative for brick and
the inside pressure (see [standing](standing.md)).

### Debris from failed components

A wall, roof or pane that fails is thrown: its one-way model's speed at failure over its
mechanism's shape, its pieces flown to where they land and judged as fragments are, the minimum
safe distance taking it in ([hazards](hazards.md#debris-from-failed-envelope-components), where
it is compared with Keys's walls and the Kasun cubicle). Each component's damage keeps how it was
thrown (`EnvelopeComponentDamage.launch`).

### Future work

- **Venting more.** [Venting](#venting-glazing-that-breaks-in-the-air) opens broken glazing and
  failed walls, roofs and slabs whole, uniform or refined, with gravity or not; a wall breached in
  part (a hole, a spalled patch) stays closed.
- **Falling glass's pieces.** Measured fragment sizes for broken annealed panes (Fletcher et al.,
  1980), so shards can be counted per area against 79 J as the ground hazard is.
- **Laminated glass's edges.** Tearing at the frame (Hooper's single-crack tests, Table 5.3),
  the edge tension's build-up, and the load's relief as a large pane moves away from it; and
  laminated panes venting in the air when they go.
- **Security film's anchorages.** A tested capacity for mechanical attachments (the open reports
  give none), the film's tearing at its edges, and a pane's flight once filmed; a deflection
  measured on a filmed pane would judge the membrane, which no open report gives.
- **Pressure–impulse curves.** Each component's peak overpressure and impulse placed against
  curves of equal damage: cheaper still, needing no time history.
- **Fragility curves.** A probability of each damage state from the same loads, where published.
