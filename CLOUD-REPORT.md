# Cloud report: the main 3D view's graphics (24 December 2026)

Branch `cloud/graphics-review`, from main at 540ce86. Scope: the workbench and explorer view drawn
by `SceneRenderer` and `Render.metal`. The Quarry Face and Ridge Cut renderer (`Sources/BlastRender/Quarry/`)
and the solver's shaders were left alone; another thread owns them.

**Nothing here has been built or run on Metal.** This box is Linux. What was checked is listed
under [Checks](#checks); the Mac has to confirm the rest.

## What changed

All in `Sources/BlastRender/Shaders/Render.metal`, plus one setting in `SceneRenderer.swift`.

1. **Edge smoothing.** The scene's blocks and the horizon are ray-traced at one ray a pixel, so
   their edges were jagged, and nothing antialiased them (no MSAA). The composite pass now reads the
   first pass's colour through a small FXAA (after Lottes, NVIDIA 2009): where the four diagonal
   neighbours differ in brightness by more than 3% (or 12.5% of the brightest), it blends along the
   edge; elsewhere it returns the pixel unchanged, so the smooth stretches of the colour scales are
   untouched. `RenderSettings.smoothEdges` (default on) passes through `RenderUniforms.clip.z`,
   which was unused, so no struct layout changed.
2. **Contact shade.** The ground darkens by up to 35% of its light at the foot of each block that
   stands on it (`low.z` ≤ 5 cm), fading over half the block's height, at most 3 m; each such wall
   darkens by up to 25% over its lowest 1.5 m (or half its height). Through the box grid, only the
   columns within 3 m are searched; that finds exactly the boxes the plain loop finds, and the
   shade is a maximum, so the two paths draw alike (`BoxGridDrawingTests`).
3. **Sky and haze.** The sky keeps its old gradient and gains a soft glow about the sun and its
   disc. The ground outside the domain fades towards the horizon's sky colour with distance
   (1 − e^(−t / 3 km)), so the ground plane meets the sky without a hard line. Inside the domain
   nothing is hazed, so the field's colours are as before.
4. **Moiré.** The 10 m ground grid, the terrain's 10 m contours and the blocks' storey lines fade
   out where they are under about three pixels apart. Before, the grid's lines crowded towards the
   horizon and, averaged, lightened the far ground into a band.
5. **Shaded sides.** Faces the sun does not reach were all lit 0.50. They now get 0.44 to 0.56
   depending on which way they face across the sun's bearing (`skyFill`), so a block's two shaded
   sides differ. The same term is used for the structure's mesh, freestanding objects and the
   thermal paint on faces, so a painted face still matches the face beneath it.
6. **Lines at the near plane.** A line with one end behind the eye was hidden whole; it is now cut
   just in front of the near plane, so long lines (stand-off lines, the cloud's track) stay drawn
   when the camera moves in among the scene.
7. **Wave march dithering.** The blast-wave ray march's per-pixel offset used a `fract(sin(…))`
   hash, which loses its spread at large arguments in fast maths; it now uses interleaved gradient
   noise (Jimenez, 2014).

A release-note fragment is in `docs/release-notes/next/viewport-look.md`.

Unchanged on purpose: every colour table the tests compare (damage, chance, warm ramp, doubt,
looks, marker), the heat and glow scales, the legends, and every struct layout.

## Checks

- **Shader syntax.** No Metal compiler here, so `Render.metal` was parsed by clang as C++ for OpenCL
  with a small shim for Metal's types and attributes. The shim itself reports 13 errors on main's
  file (OpenCL's rules on vector casts, and `local` being a keyword there). The changed file gives
  the same 13 and no new ones. That catches typos and type errors in the new code, not Metal-only
  rules.
- **A CPU preview.** The ground, blocks, shadows, sky and edge smoothing were ported to NumPy and
  drawn for a 36-block town before and after (no field tint):
  `/mnt/project-files/graphics-review/preview-street-level.png`, `preview-from-above.png` and
  `preview-edges-zoomed.png` (each before above or left, after below or right), with the script beside
  them. They show the intended look; the GPU's output may differ in detail.
- `python3 Scripts/check-doc-links.py`: passes. `Scripts/check-shader-mirrors.py`: 0 findings.
  `Scripts/test-check-shader-mirrors.py` and `Scripts/test-release-notes.py`: pass.
  `release-notes.py check`: 30 fragments well formed.
- Swift on Linux (6.4 is installed here): `swift test --filter "RenderLayout|Explorer|EnvelopeDamage"`,
  the BlastModelTests that read `Render.metal`'s structs and colour tables, passed: 23 tests in 3
  suites. BlastRender itself (Metal) cannot build here.

## For the Mac

1. `make check-affected` should compile `Render.metal` (any Metal error fails `SceneRenderer.init`,
   and the view draws nothing). Tests most likely to notice: `BoxGridDrawingTests` (the contact
   shade must match between the paths; FXAA may move a few tie pixels), `MaterialRenderingTests`
   (wall chroma; the shade scales light, not hue), `TerrainDrawingTests`.
2. Look at a district in the explorer, the street canyon and a structure run, from above and near
   the ground: are the blocks' feet, the horizon and the edges better, and do the colour scales read
   as before?
3. Time a frame (`docs/performance.md#display` gives 1 to 5 ms at 1400 × 875). The contact shade
   loops over the blocks for each ground pixel when there are 256 or fewer, as the shadow test
   already does; FXAA is nine texture reads a pixel. Neither has been measured.

## Review: what else would improve the view, not done

- **The structure casts no shadow, and receives none.** The deformable mesh, shells and beams are
  rasterised over the ray-traced scene without a shadow test either way, so a collapsing building
  has no shadow on the ground. A shadow map from the sun (or a shadow ray against the mesh's boxes)
  is the largest gain left; days of work, and it needs a Mac to tune.
- **Colours are written as display values into a plain `bgra8Unorm` target**, while
  `MaterialAppearance.colour` is documented as linear RGB. The values were evidently chosen by eye
  as display values, so the comment is what is wrong; an sRGB target would lighten everything and
  break the match with the legends. Worth correcting the comment, not the pipeline.
- **The glass reflects its own sky**, not `skyColour`; a small mismatch, worth unifying once the
  new sky is seen.
- **The wave's march takes 192 steps whatever the path's length**, and skips no empty air. Empty-
  space skipping by the field's coarse maximum would cut the composite's cost for small waves.
- **The thermal paint has no shadows or contact shade**, so painted surfaces look flatter than the
  field-tinted ones beside them.

## Discrepancies found

- The `MaterialAppearance.colour` comment calls the colours linear RGB, but the renderer writes them
  as display values (above).
