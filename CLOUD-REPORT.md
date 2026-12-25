# Cloud report: macOS 27 baseline and the new project saving

Branch `cloud/macos-27`, from main at 1e10a56, 25 December 2026. Nothing here has been built with
Metal, AppKit or SwiftUI: the cloud box is Linux. The Studio must build and check it before it
merges, and it should merge only **after 0.10.0 is cut**, because its release-note fragment says
0.10.0 is the last release for macOS 15 and 26.

## What is done

1. **d5cf6b9, minimum raised to macOS 27** (Louis agreed, 25 December 2026). `Package.swift`
   (`.macOS("27.0")`, the string form, so it does not depend on PackageDescription naming `.v27`),
   `Support/Info.plist` (`LSMinimumSystemVersion` 27.0), `Xcode/project.yml`, `Scripts/release.py`
   (`MINIMUM_MACOS`) and its test, the README and `docs/using-the-app.md`, and the fragment
   `docs/release-notes/next/macos-27.md`. iOS stays at 18 (`Support/Viewer-Info.plist`), as asked.
2. **2f26da0, projects open and save through SwiftUI's macOS 27 document protocols.**
   - `ProjectFile` (`Sources/BombCAD/ProjectFile.swift`) is an `@Observable` `Document`. It reads
     with `FileWrapperDocumentReader` and writes with `FileWrapperDocumentWriter`, through the same
     `ProjectDocument(fileWrapper:)` and `packageWrapper(existing:)` as before. The file format is
     unchanged, so projects open in both directions between this build and 0.10.0.
   - Edits are registered with the window's undo manager. SwiftUI only marks a class document as
     edited, autosaves it and asks before closing it for changes registered there. The
     `FileDocument` binding used to do this for us.
   - On save, each file in the archive is carried over from the previous package when its bytes on
     disk are exactly the bytes about to be written (`PackageCarryOver` in BlastModel: size first,
     then a full comparison). It never relies on what the project held when it was opened,
     because a later save, or one that failed, can leave the disk different. Kept runs' `runs/`
     folders were already carried over.
   - The writer builds the whole new package in memory before returning and never changes the
     previous package in place. Anything it throws, it throws before a byte is written.
   - The four export-only documents (CSV, layout JSON, envelope JSON, repair reports) become
     `Transferable` and use `fileExporter(isPresented:item:contentTypes:…)`, which needs macOS 14.
     With a macOS 27 minimum, `FileDocument` would warn and `make build-strict` would fail.

## Tests

- Linux: `swift test --filter PackageCarryOverTests` runs 4 tests, and all pass. BlastModel and
  its tests build cleanly (160 s).
- Unbuilt, for the Studio: `ProjectSaveCarryOverTests` (BombCADTests), 4 tests. An unchanged save
  carries every file over and writes the same bytes as a save from scratch, which is what 0.10.0
  writes. A changed scene is written while the rest is carried over. A file changed on disk at the
  same length is written again. A save that throws leaves the package untouched.
- `python3 Scripts/check-doc-links.py`, `Scripts/test-release.py` and
  `Scripts/test-release-notes.py` all pass. The changed Swift files pass `swiftc -parse`, which
  checks syntax only and does not type-check them.

## What the Studio must check

1. `make build-strict`. Look for type errors in `ProjectFile.swift`, which I wrote from Apple's
   documentation pages without a compiler. Also look for macOS 27 warnings that the new minimum
   brings, such as the `@State` macro change or the Swift Charts conditional warning.
2. `make check-affected`, including the new `ProjectSaveCarryOverTests`.
3. By hand:
   - Make a new project, edit it, and check the window shows it as edited. Save it, edit it again,
     and close it: it should ask. Then try File ▸ Revert To and Save As.
   - Open a project saved by 0.10.0, save it, and open it again in 0.10.0.
   - Try the Open and Save buttons in `ContentView`, which send `NSDocument` actions, and the
     projects Nearby offers, which come from `NSDocumentController.shared.documents`. I couldn't
     confirm that the new document system still makes `NSDocument`s.
4. **A save that fails partway.** SwiftUI's coordinated save writes the package to disk, and
   Apple's pages don't say whether a save that fails there leaves the old package whole. To test
   it, run `hdiutil create -size 40m -fs APFS -volname SaveTest /tmp/savetest.dmg && hdiutil
   attach /tmp/savetest.dmg`. Save a project with a kept run onto `/Volumes/SaveTest`, then fill
   the volume with `mkfile`, leaving less free space than the project takes. Edit the project and
   save. It should fail with an error, and the package should still open with its old contents.
   Afterwards run `hdiutil detach /Volumes/SaveTest`.
5. Time saving a large project (a district with kept runs) on this branch and on main.
   Carry-over should help most where imported models make up much of the archive. That is
   unmeasured.

## What else the higher minimum touches

- **Homebrew cask** (`emmettl/homebrew-tap`, `Casks/bombcad.rb`). That repository isn't reachable
  from here. Its `depends_on macos:` line needs macOS 27's symbol, and
  `brew ruby -e 'p MacOSVersion::SYMBOLS'` shows the name Homebrew uses. Change it when the first
  release that needs macOS 27 is published, not before, or `brew install` stops offering 0.10.0.
- **CI runners**: the self-hosted Macs in `.github/workflows/check.yml` and `nightly.yml` must run
  macOS 27 with Xcode 27. The Studio already builds with the macOS 27.0 SDK (seen in a benchmark
  log on main). I couldn't tell which macOS the CI mini runs.
- **ContinuumKit pin** (alpha.30): not affected. ContinuumKit declares macOS 15, which is fine
  inside a macOS 27 app.
- **Old-version checks to remove**: none. BombCAD has no `#available` or `@available` version
  checks. The scratch packages in `Scripts/prepare-qr-coupled-capture.py` and
  `Scripts/check-grouped-gas-reference.py` declare macOS 15, which is harmless, so I left them.

## Swift 6.4 put to use: branch `cloud/swift-6-4` (on top of `cloud/macos-27`)

These changes are in BlastModel only, so Linux builds and tests them. EnvelopeSDOF,
EnvelopeDamage and the other files that open branches change were left alone.

- **Locks.** Four commits, one per file. `Flag` (ThermalVisibility) becomes an `Atomic<Bool>`.
  The protection search's `ChanceCache`, the protection `Evaluator`'s raster and feature caches,
  and `FireballShape`'s shared sampling now sit behind `Mutex`es. All four drop
  `@unchecked Sendable`, so the compiler now checks them, and `Evaluator`'s other stored
  properties turned out to be `Sendable` already. Each lock is held over the same work as before.
  The other `NSLock`s in BlastModel are in files other branches are changing (EnvelopeSDOF,
  FacadeGlassProbability, the live surrogate), or guard raw pointers that a lock can't make
  checkable (`QuarryPoseCache`), or are throwaway locks inside a study. Those are left for later.
- **Span: measured, and not adopted for hot loops.** A 400 × 400 stencil loop like the solver
  kernels (`/mnt/project-files/macos-27/span-vs-pointers.swift`, `swiftc -O`, x86-64 Linux) gave
  bit-identical results, but took 0.217–0.239 s with `MutableSpan` against 0.155–0.196 s with
  `withUnsafeMutableBufferPointer`. The span is 15–40 % slower because it keeps its bounds
  checks in release builds. A class's array also can't be borrowed as a span across a method
  (the compiler refuses: "lifetime-dependent variable escapes its scope"), so each kernel would
  need restructuring as well. The kernels keep their unsafe buffers. Repeated on the Studio,
  spans are about 55 % slower on Apple silicon (see "Studio build" below).
- **Tests:** on Linux the full BlastModel suite passes, 1,116 tests in 227 suites (`swift test --filter BlastModelTests`, 39 minutes), with no warnings from the changed files. The suite pins the protection search's and the fireball's outputs, so they are unchanged. The Mac still needs `make build-strict`.

## Making the most of Swift 6.4 (the rest of the plan)

BombCAD already builds in Swift 6 language mode with strict concurrency. Its 482 test files all
use Swift Testing, with none on XCTest. Since everything now runs on macOS 27, the newer standard
library types can be used without availability checks. In order of value:

1. **`Span` and `MutableSpan`** in place of the 202 `withUnsafe(Mutable)BufferPointer` uses
   (53 files). Measured above: slower in hot loops. Use spans only in new code that is not hot.
2. **`Mutex` (Synchronization) in place of `NSLock` plus `@unchecked Sendable`.** There are 40
   `NSLock`s in 34 files and 62 `@unchecked Sendable`s; four are done on `cloud/swift-6-4`. A `Mutex` lets the compiler check what
   each lock guards, and many of the `@unchecked` markings can go.
3. **`InlineArray`** for small fixed-size arrays on hot paths, which then need no heap
   allocation. I haven't surveyed where these are; a profile on the Studio should pick them.
4. **`@diagnose`** to silence one known warning at its site, rather than restructuring code, where
   `make build-strict` would otherwise fail.
5. **Async `defer`** for cleanup that has to await, such as stopping a sweep or closing a remote
   worker's connection when a task ends.
6. **Swift Build** is now SwiftPM's default build system. Check that `Scripts/build-dir.py`'s
   linked `.build` folder still works with it.

## The other macOS 27 features (a plan, not done)

1. **Metal tensors (TensorOps)** for the learned field network, which today is a U-Net built with
   MPSGraph (`LearnedFieldNetwork.swift`). On M5 chips each GPU core has a neural accelerator that
   TensorOps uses. First, time the network on an M5 Pro mini against the Studio to see whether
   MPSGraph already uses the accelerators. Port only if it doesn't.
2. **Core AI** for new learned models trained in PyTorch, which `coreai-torch` converts to an
   `.aimodel`. That would replace hand-built MPSGraph code. The live-response retrain is a natural
   first candidate.
3. **JACCL** (Apple's library for exchanging data over RDMA, usable from C++ without MLX) with
   ring layouts, for the M5 Pro minis. It needs only macOS 26.2. It removes the full-mesh limit,
   under which the Studio could link with only three minis.
4. **MetalFX** (upscaling, denoising) and **Spatial Preview** (exported USD on a Vision Pro): low
   priority.

Sources: Apple's documentation for `ReadableDocument`, `WritableDocument`,
`FileWrapperDocumentReader`, `FileWrapperDocumentWriter`, `URLDocumentConfiguration`,
`DocumentGroup`, `UndoManager.registerUndo(withTarget:handler:)` and
`fileExporter(isPresented:item:…)`. Also the macOS 27 release notes, Apple's "What's new in
Swift" page, and WWDC26 sessions 233, 324 and 330.

## Studio build (25 December 2026)

Rebased onto main at 5203fe32 as `cloud/studio-check-27` and built on the Studio (Mac Studio,
M4 Max, macOS 27.3.1, SDK 27.3, Swift 6.4.4). The first strict build failed; the fixes below make
it pass. Nothing has been merged: merging this branch and `cloud/swift-6-4` waits for Louis.

### Fixes

- **New and imported projects** (`NewDistrictView.swift`, `ContentView.swift:178`). SwiftUI's
  `NewDocumentAction` now takes a `ReadableDocument` instance, and a `ProjectFile` could be made
  only from a `URLDocumentConfiguration`, which has no public initialiser. `ProjectFile` gains
  `init(project:)` with no configuration: a window opened from New District or a JSON import has
  no saved location until its first save, as before. The window takes the file's URL from its
  configuration, or else from the `documentConfiguration` environment value once saved.
- **The clip writer** (`Sources/BlastRender/Quarry/QuarryClip.swift`). The pixel-buffer adaptor,
  `startWriting()` and the readiness polling are deprecated in macOS 27. The writer now uses
  `inputPixelBufferReceiver(for:pixelBufferAttributes:)`, fills buffers from the receiver's pool
  and appends them with `appendImmediately`. `QuarryRenderer.pixelBuffer(pool:)` became
  `copy(into:)`. The receiver exists from iOS 26, so the writer and recorder are marked
  `@available(iOS 26.0, *)`: the iPad viewer (iOS 18) builds BlastRender but makes no clips.
- **Smaller fixes:** `IFCStructureReportView.swift` interpolates instead of adding `Text`s
  (deprecated); a test's `try` moved out of `#expect`; three export documents lost initialisers
  identical to the synthesised ones (lint).

### Results

- `make build-strict`: no warnings. `make lint`: clean.
- `make check-affected`: 512 app tests in 127 suites, 1,141 model tests in 233 suites and 683
  core tests in 156 suites pass, and the iPad viewer builds for the iOS Simulator.
- **Quarry clip.** The `face-still` clip (`hillsideblast clip --blocks 110000 --poses
  rock-strong/face-poses --seconds 4.2`, 126 frames, 1920 × 1080, 30 frames a second, HEVC)
  rendered with main (5203fe32) and with this branch. Frames decoded at each 0.5 s are
  pixel-identical between the two (mean absolute difference 0.000 of 255), as they are between
  two renders on main; the files differ only in their container's metadata. Time to make the
  clip: 6.4 s on the branch against 6.5 s with the 0.10.0 release, 45 ms against 48 ms a frame.
  An earlier comparison against the 0.10.0 release differed by about 1–2 of 255, from rendering
  changes on main since 0.10.0, not from the writer.
- **Saving, on copies only** (a temporary test, not committed, in `/Volumes/StudioData`):
  - A project written by main, opened, edited and saved by the branch, then read by main:
    the edit reads back and the rest of the scenario is unchanged.
  - On a 40 MB APFS disk image filled to about 1 MB free, a save that needs 5 MB fails with
    "there isn’t enough space" (Cocoa error 640), and the package on the image then reads exactly
    as before the save. No partial files were left beside it.
  - These drive `packageWrapper(existing:)` and `FileWrapper.write(…, options: .atomic,
    originalContentsURL:)`, as a document save does. SwiftUI's own coordinated save and its
    error sheet in the app were not exercised: I had no access to drive the app.
- `CLOUD-REPORT.md` is on main since the trial merge (5203fe32). It stays on this branch for
  review; it should be dropped from main's tree when this branch is merged.

### `cloud/swift-6-4` on top (`cloud/studio-check-64`)

The five Swift 6.4 commits cherry-picked cleanly onto this branch.

- `make build-strict`: no warnings. 1,141 model tests and 683 core tests pass.
- 511 of 512 app tests pass. `RunTimelineTests.aTimelineSpansTheRunWithinItsBudget` failed once,
  with the Mac's load average at 40–66: the recorder never doubled its interval and used 35.9 kB
  against an 8 kB budget. It passed twice when run alone. The branch does not touch the timeline;
  the recorder widens its interval only once its writer has finished a frame
  (`RunTimeline.swift`, `writer.progress`), and on a very busy Mac the writer can finish none
  before the run ends. This is a load-dependent flake on main too, not a regression; it is left
  for a separate fix.
- **Span on Apple silicon.** The same stencil (`span-vs-pointers.swift`, `swiftc -O`, Swift
  6.4.4) on the Studio, load average about 20: 0.072–0.081 s with unsafe buffers against
  0.111–0.122 s with `MutableSpan`, over six runs each, with bit-identical results. Spans are
  about 55 % slower here, more than on Linux, so the kernels keep their unsafe buffers.
