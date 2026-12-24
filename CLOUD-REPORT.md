# Cloud report: the main 3D view's graphics (24 December 2026, two rounds)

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

### Round 2 (24 December 2026, later the same day), each in its own commit

8. **Shadows for the deforming structure** (commit "the deforming structure casts and receives
   shadows"). A depth-only pass draws the structure's solids, shells and beams, the freestanding
   objects and the blocks from the sun into a 2048 × 2048 map fitted to the domain, on frames that
   have a structure or an object. The ground, the blocks, the terrain, the structure and the objects
   read it with four filtered taps (`sunlit`), offset a texel and a half along the normal against
   self-shadowing, with a slope-scaled depth bias of 2 in the pass. The blocks keep their exact
   ray-traced shadows; the map adds the structure's. The vertex shaders now share one projection
   (`projectMesh`), orthographic for the sun's view, flagged by `MeshUniforms.sun.w` = 1 (unused
   before), so no layout changed. Glass casts no shadow. `RenderSettings.structureShadows` (default
   on) turns it off. Texel size: about 3 cm on a 60 m domain, 1 m on a 2 km district.
   **To drop it on the Mac, revert this commit and the paint commit (10), which uses it.**
9. **Glass reflects the scene's sky** (`skyColour`) instead of a paler sky of its own. Independent
   of 8.
10. **Paint shaded as its surface.** The thermal radiation's and the charge inference's paint had
    no shadows and no contact shade, so painted faces looked flatter than the field-tinted ones
    beside them. `paintFragment` now takes the blocks' shadows by a ray, the structure's from the
    map and the ground's contact shade.
11. **Comments.** `MaterialAppearance.colour` and `MeshOut.appearance` said linear RGB; the values
    are display values (below).

Not done, on purpose: **empty-space skipping in the wave's march.** It needs a coarse maximum of
the field rebuilt each frame (a compute pass) and variable steps, which change the march's
dithering; the composite is only part of the 1 to 5 ms frame, and with no way to time it here
the gain is a guess. Worth doing only if a Mac profile shows the composite costly on large
districts.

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
  suites, after each round. BlastRender itself (Metal) cannot build here. The shader's clang parse
  shows no new errors after round 2 either (the shim gained `sample_compare`).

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
   already does; FXAA is nine texture reads a pixel; the shadow pass draws the structure a second
   time, and every block, on frames with a structure. None has been measured.
4. Shadows: run a structure (the three-storey building, a collapse) and look for acne (speckled
   self-shadow on sunlit faces) or peter-panning (shadows detached from the feet). The knobs are the
   offsets in `sunlit` (1.5 texels) and the pass's `setDepthBias(0, slopeScale: 2, clamp: 0.01)`.
   Check a district run too: the map then covers the whole district, so a structure's shadow is
   coarse but should still be there, and blocks must not shade themselves.
5. The Swift in `SceneRenderer.swift` was parsed (`swiftc -parse`) but not type-checked: it needs
   Metal. Likeliest slips, if any, are there.

## Review: what else would improve the view, not done

Round 2 took the structure's shadows, the glass's sky, the paint's shade and the colour comment.
Left:

- **The wave's march takes 192 steps whatever the path's length**, and skips no empty air (see
  above for why it was not done).
- **Fragments, debris dots and rubble lumps cast no shadow.** Dots are screen-sized and would need
  their own pass; small gain.
- **The structure has no contact shade where it meets the ground**, only its new shadow.

## Discrepancies found

- The `MaterialAppearance.colour` comment called the colours linear RGB, but the renderer writes
  them as display values; the comment is corrected. `MaterialAppearanceTests`' colour-blindness
  check (Machado et al., 2009) still treats them as linear RGB; strictly it should decode sRGB
  first. Left alone: the test's pairs are far apart, and changing it is a test decision.
