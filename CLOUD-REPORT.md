# Studio check: three cloud branches built and run on the Mac Studio (24 December 2026)

Branch `cloud/studio-check`, from `cloud/graphics-review` at ad8a023d, with two fixes on top. Built
and run on the Mac Studio (M4 Max, 36 GB) in fresh clones; nothing merged, nothing pushed elsewhere.
The machine was heavily loaded throughout by other work (load average 50 to 475), so every timing
below is noisy and should be repeated in a quiet window before it decides anything.

| Branch | Commit tested | Builds (Metal included) | `make check-affected` |
|---|---|---|---|
| `cloud/graphics-review` | ad8a023d, plus the fixes here | yes | failed `make lint`; after the fix, 358 tests in 86 suites, see below |
| `cloud/quarry-defects-153` | 92bd9da6 | yes | passed: 59 tests in 7 suites, iPad viewer built |
| `cloud/blast-engine-review` | 9887f3ee (code); 089808c6 differs from it only in CLOUD-REPORT.md | yes | passed: 339 tests on the Mac, 395 in 74 BlastModel suites on bombcad-pc |

## cloud/graphics-review

**Fixes on this branch.**
1. *Lint* (commit 3842edd2): `swift format lint --strict` failed on four long lines in
   `SceneRenderer.swift`; they are wrapped as `swift format` wants. No code changed.
2. *Wave dithering* (commit bb210e7d): with interleaved gradient noise the wave's ray march drew
   concentric rings and moiré over the wave, plainly visible over Beirut at 4 m cells from a low
   view. The pattern is structured, and with no frames averaged its structure shows. The jitter now
   comes from PCG's output step on the pixel's integer coordinates (O'Neill, 2014): white noise like
   main's sine hash, without its loss of spread in fast maths. Checked by eye on the same frame
   (`gpairs/dome-zoom3.png`: main, the branch, the fix).

**Tests.** `Render.metal` compiles and the view draws. Of the 358 tests, 347 passed in the first
run; the 11 others all stopped at their 600 s time limit at load averages of 200 to 475, none with
any other failure. Rerun at load about 130, 51 of those 52 tests (the 14 suites, with
`BoxGridDrawingTests`, `MaterialRenderingTests` and `TerrainDrawingTests`) passed; the explorer's
square test hit the limit again. Run alone, one after the other at load 50 to 60, `ExplorerModelTests`
passed on main and on this branch: the square test took 241 s on main and 362 s here, the suite
905 s and 1,196 s. That may be the load, which rose a little between the two runs, or the renderer;
it is worth timing again on a quiet Mac. One `Scripts/test-ship.py` run failed on a temporary
folder's clean-up and passed when rerun (not this branch's code).

**Renders**, `blastbench snapshot` from a checkpoint saved by main's build, so before and after
draw the same state, at 1,400 × 875: the street canyon (30 ms), the three-storey building (120 ms,
149 elements failed) and Beirut's 1 km scene at 4 m (250 ms), each from the default view and a low
one. Pairs (main above, branch below) in `$BOMBCAD_DATA/studio-check-1224/gpairs/`.
- Shadows: the building casts a shadow on the ground that reaches its foot; no acne on its sunlit
  faces and no peter-panning seen. The district's blocks do not shade themselves.
- Contact shade at the blocks' feet, the softer edges and the shaded sides' two tones all show.
- The haze joins the district's ground to the sky; main's hard grey band at the horizon is gone.
- The colour scales read as before.

**Frame time** (GPU time of one offscreen frame, three renders each, ms; main was run before and
after the branch):

| Scene | main | branch | main again |
|---|---|---|---|
| Street | 3.3–3.9 | 1.7–2.6 | 3.3–5.9 |
| Street, low | 2.5–5.8 | 1.9–5.5 | 2.5–2.6 |
| Three storeys | 8.9–11.0 | 13.7–15.4 | 10.3–12.2 |
| Three storeys, low | 7.2–22.7 | 14.2–15.4 | 11.1–11.4 |
| District | 5.9–8.3 | 7.5–11.2 | 7.5–9.3 |
| District, low | 7.5–8.0 | 6.4–10.7 | 6.9–9.3 |

With a structure the frame looks about 3 to 4 ms dearer, which fits the shadow pass drawing the
structure a second time; the other scenes are within the noise. These frames are single cold
renders, not the app's steady drawing, and include the first use of the shadow map.

## cloud/quarry-defects-153

`make check-affected` passed (covered tier). Release builds of main and the branch rendered stage
3q's poses with its own `clips.sh` (`ridgestill crag cragnear cragend screeclose soilclose
facestill floor floorfar`), pairs in `$BOMBCAD_DATA/studio-check-1224/pairs/`. The thin plate off
the long crag's end is gone, and the fin at its end too; the top bed is set back and the joints
step. Judging whether the crags now read as courses is left to Louis.

GPU draw a frame (Record Clip, medians, ms), interleaved builds:

| View | main | branch | main with the branch's shader only |
|---|---|---|---|
| Ridge | 15.9, 15.8, 15.1, 18.1, 16.8 | 21.8, 20.3, 18.1, 17.9, 13.7 | 17.9, 18.4, 12.6 |
| Face | 42.4, 32.3 | 32.9, 30.4 | not run |

At this load the rounds spread by 5 ms, so the target of at most +1 ms could not be judged; the
first two rounds suggested the ridge slower, the next three did not.

## cloud/blast-engine-review

Tested at 9887f3ee; the newer 089808c6 changes only CLOUD-REPORT.md, so the code is the same.
`make check-affected` passed: 180 and 159 tests on the Mac and 395 in BlastModel's 74 suites on
bombcad-pc. The covered tier ran no digests (no solver core changed), so bit-identical digests with
the options off were not shown here; `make ship ARGS=--full` or the nightly full check would show
them. The options were not tried on.

## Discrepancies found

- **The Mac's build guard and BombCAD clash.** `~/.local/bin/swift` (native-build-storage) runs
  any `swift` subcommand other than build, test, run or package as `swiftc`, so `swift format`, and
  with it `make lint` and `make check-affected`, fails with "error opening input file 'format'".
  It also refuses BombCAD's `.build` link to StudioData ("Existing unrelated link preserved"). Here,
  in this session only, a wrapper sent `swift format` to Xcode's `swift-format` and passed every
  other command to the guard unchanged, and `BOMBCAD_BUILDS=` kept each clone's `.build` a plain
  folder for the guard to manage. The guard itself was not changed and ran every build.
- **The guard stops builds at random.** Its size check runs `du`, and a temporary file vanishing
  mid-build makes `du` fail, which the guard treats as fatal (exit 75, "Cannot measure scratch").
  It stopped two builds here; rerunning picks up where they left off. Ignoring `du`'s complaints
  about vanished files would fix it.
- The structured dither in item 7 below, fixed here.

---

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
   noise (Jimenez, 2014). **Replaced on the Studio** by an integer hash of the pixel (PCG's output
   step): interleaved gradient noise drew rings over the wave (see the Studio check above).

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
