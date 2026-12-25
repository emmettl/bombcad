# Cloud report: the December improvements combined, for after 0.10.0

Branch `cloud/integration-after-0.10.0`, from main at 540ce86b, 25 December 2026. Written on the
Linux cloud box: BlastModel and its tests were built and run here with Swift 6.4; BlastCore,
BlastRender, Metal and the app were **not** built or run. Nothing was merged to main, and the source
branches were left as they were. This branch is meant to land after 0.10.0 ships.

## What is merged

| Branch | Commit merged | What it brings |
|---|---|---|
| `cloud/studio-check` | 1b09fbd | all of `cloud/graphics-review` (ad8a023, its ancestor) and the two Studio fixes: lint, and the wave march's jitter from an integer hash |
| `cloud/quarry-defects-153` | 92bd9da | crags without plates or straight courses, crowned crag tops, scree in shade, more cobbles (emmettl/bombcad-work#153) |
| `cloud/blast-engine-review` | 37ad473 | sheet pull-off from the permanent set as the default; fixed supports that yield and edge fixity as options, off |
| `cloud/outcome-spread-120` | 1e890e7 | a spread of outcomes (emmettl/bombcad-work#120): the model, and the explorer's "Show other ways it could go" (unbuilt) |

`cloud/graphics-review` was not merged separately because `cloud/studio-check` already contains it.
`cloud/outcome-spread-120` was taken as it stood at 1e890e7; a further off-by-default commit was
expected on it and is **not** included. Merge it on top when it lands.

All five branches start from main at 540ce86b and touch different files, apart from the root
`CLOUD-REPORT.md`, which each wrote. That was the only conflict. This file replaces those reports;
each branch keeps its own, and they remain the record of what each found:
`git show origin/cloud/<branch>:CLOUD-REPORT.md`.

## Review where the branches meet

- **Sheet roof default and the outcome spread.** The roof fix changes `SDOFResponse` (a new
  optional `lowestAfterPeak`) and `EnvelopePanel.sheetPullOff`. The spread keeps each draw's worst
  roof level through `structureProbabilities(keepDraws:)`, which calls the same damage code, so its
  draws follow the new default with no change needed. `OutcomeSpread` ranks by glass, walls and the
  glass thrown, not by roof, so its picks are not reordered by the roof fix. `SDOFResponseMemo` is
  in memory only and keyed on the system and load, so no stale response without `lowestAfterPeak`
  can be read back.
- **Graphics and the quarry scenes.** The graphics work is in `Render.metal` and
  `SceneRenderer.swift`; the quarry work is in `QuarryRender.metal`, which `SceneRenderer` does not
  use. No shared struct changed (`Scripts/check-shader-mirrors.py`: 53 pairs and 6 copies, 0
  findings). The shadow map, edge smoothing and other main-view changes therefore do not reach the
  quarry renderer, and the quarry changes do not reach the main view.
- **App code.** Only `cloud/outcome-spread-120` touches the BombCAD target; nothing else on this
  branch changes the APIs it calls (`glassProbabilities(keepDraws:)`, `GlassDraw`,
  `structureProbabilities`).
- **Makefile.** `cloud/blast-engine-review` adds `test-fixed-supports-yield.py` to `ci-test`; it
  passes.

No bug was found at the seams, so this branch has no fixes of its own beyond the merges and this
report.

## Test results (Linux)

- **BlastModel on Linux** (`swift build --build-tests`, then `swift test`): built with no errors;
  1,127 tests in 229 suites passed, none failed, in 30 minutes. That is every suite of the four
  branches together, including `OutcomeSpreadTests` with the sheet roof default on.

- `python3 Scripts/check-doc-links.py`: passes.
- `python3 Scripts/release-notes.py check`: 33 fragments well formed.
- `python3 Scripts/check-shader-mirrors.py`: 0 findings, 1 allowed.
- `python3 Scripts/reference/test-fixed-supports-yield.py`: OK.
- **Metal syntax check** (clang parsing the shaders as C++ for OpenCL with a shim header; see the
  graphics report): `Render.metal` and `QuarryRender.metal` give the same 14 and 66 shim-only
  errors as main's files, and no new ones. This catches typos and type errors, not Metal-only rules.

## What still needs the Mac

- `make ship`'s steps: `make lint`, `make build-strict`, and `make check-affected` with Metal and the
  app. The Studio check built and tested the graphics, quarry and blast engine branches separately
  (blast engine at 9887f3e, before the roof default in 37ad473), not this combination and not
  `cloud/outcome-spread-120`.
- The explorer's "Show other ways it could go" has never been compiled.
- The roof default moves results, so it needs `make ship ARGS=--full` with the reason given, the
  live response retrained for sheeted constructions, and `blastbench adblast --envelope` rerun.
- A look on a real screen at the quarry scenes and the main view, and frame timings in a quiet
  window (the Studio check saw structure frames 3 to 4 ms slower on a heavily loaded machine).
- Release-note fragments from all four branches are in `docs/release-notes/next/`; if 0.10.0's
  assembly clears that folder first, these stay as new files for the next release.
