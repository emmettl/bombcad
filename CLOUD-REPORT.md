# Cloud report: quarry defects, emmettl/bombcad-work#153

Branch `cloud/quarry-defects-153`, from main at 540ce86b, 24 December 2026. Written on Linux: no
Metal, no app. BlastModel was built and tested here; BlastRender's shader changes were not compiled
or seen. Nothing was looked at in the app or on a real screen.

## Done

- **The thin plate off the long crag's end** (Ridge Cut). Found by exporting the crags from
  BlastModel and measuring the mesh row by row: a lower bed's front, about 1.2 m along and 1.0 m
  high, left standing alone where the beds over it were gone. `outcropMesh` now sinks such plates
  and fins on crags after their ends settle (`cragSlender`, `cragPlate`). New test
  `QuarryFlankTests/cragPlates` fails on main (a piece 1.21 m along, 1.01 m high) and passes now.
- **Crag courses** (Ridge Cut): joints below the top bed step up to 0.7 m from bed to bed
  (`cragJointStep`); partings step by up to 0.25 of a bed where blocks have settled (`cragSettle`);
  the top bed is gone from about a third more of its blocks (`cragTopKept`) and is set back 0.25 m
  behind the bed below. New randomness comes from the noise hash, so the crags' layouts are kept.
  The outcrops' fin rule is now a function shared with crags; the outcrops are unchanged.
- **Scree in shade** (both scenes; `screeGround` in `QuarryRender.metal`, unbuilt): steep facets
  darker by up to about a fifth, and a deeper contact shadow in the grit right against a proud stone.
- **More large floor stones** (Quarry Face; `quarryFloor`, unbuilt): cobbles in 0.18 of cells (was
  0.14), sunk 0.6 as deep.
- Doc: `docs/hillside-blast.md`, "Stage 3s". Release-note fragment
  `docs/release-notes/next/quarry-crags-and-scree.md`.

- **Second pass, the same day.** The long crag's top was one plane 8 to 9 m deep following the
  bed's dip, the slab seen from along the flank: it is now crowned toward its front (`cragCrown`)
  and lumpy at about a metre. A crag's soft beds now weather back by 0.3 to 1.3 of their depth along
  the run instead of one depth all along, so their dark lines come and go. Doc: "Stage 3s, second
  pass" in `docs/hillside-blast.md`, which also gives a code-reading diagnosis for the gravel
  facets and the dust items for the Mac session (no values guessed).

## Not done

- The outcrop slab close in that tapers toward its far end: a stricter end rule changed no
  measured end and was reverted. It needs stage 3q's `slabc` pose (on the Studio) to find the slab.
- The floor gravel's soft facets, and every dust item in #153 (the face's dark band, the arch, grey
  recesses, speckle; the ridge plume's middle and stem, the crest close shot's haze, the haze at
  12 s, the lean): these are judged in the app's renderer and were left.
- The decision on the ridge crest's bedding lines is still the user's.

## Tests

- `swift build --target BlastModel`: builds, no warnings in the changed files.
- `swift test --filter "QuarryFlankTests|QuarryRidge|QuarryFace"` with the crag changes: 44 tests in
  4 suites passed (about 20 minutes). After adding `cragPlates`, `--filter "QuarryFlankTests|QuarryRidge"`:
  27 tests in 3 suites passed; again after the second pass, 27 passed.
- `python3 Scripts/check-doc-links.py`: passes. `python3 Scripts/release-notes.py check`: passes.
- `swift format lint` on the changed Swift files: clean.
- `QuarryRender.metal` parsed with clang as C++ for OpenCL against a stand-in Metal header (the
  project's `metal-check.sh`): 68 errors on main's file, all from the stand-in, and the same 68 on
  this one, so no new syntax or type errors. That is not a Metal compile.

## For the Mac

1. `make build-strict`, then the Ridge Cut's default view and the stage 3q poses (`crag`,
   `cragnear`, `cragend`, `screeclose`, `soilclose`) and the Quarry Face floor (`floor-near`),
   before and after.
2. Frame cost: the crag meshes change only in vertex heights, so no change is expected; the scree
   and floor shaders add a few operations per pixel. Measure as stage 3q did (target within +1 ms).
3. The floor's far tone moves slightly with the cobble share; measure its mean near and far.
4. Judge whether the crags still read as courses from a little way off (they still do somewhat in
   the stand-in renders) and as stacked shelves from their ends.
5. For the gravel and the dust, start from the diagnosis in "Stage 3s, second pass".

## Discrepancies found

- The outcrops' plan test (`outcropEnds`) cannot see a plate that touches the rest of a piece in
  plan; it was blind to the crag plate for that reason. `cragPlates` checks along the mesh's rows
  instead.
- Stand-in renders (three.js, one sun and sky light) are in the project's shared files, `quarry-153/`.
