# Cloud report: BombCAD 0.10.0 release notes (draft)

Branch `cloud/release-notes-0.10.0`, from main at `540ce86b`. A draft for review: no release, tag
or version change was made, and nothing was built (this box has no Metal).

## What was done

- **`docs/release-notes/0.10.0.md`**, written in the shape of 0.9.0's notes: header (build 23 and
  the commit are to be filled in at release), the main changes, New and Known limitations.
- **The 30 fragments in `docs/release-notes/next/` are folded into it and removed**, as
  `release-notes.py assemble` would. All 41 commits since `v0.9.0` are Quarry Face and Ridge Cut
  work, and both scenes are new since 0.9.0, so the 27 "changed" and "fixed" fragments described
  changes to unreleased stages that a 0.9.0 user never saw. They are condensed into two New
  paragraphs (one per scene, as they stand on main) and three limitations. Their detail stays in
  `docs/hillside-blast.md` and `docs/ridge-cut.md`, which the notes link to.
- Fragments added later (the quarry work continues, bombcad-work #153) can still be assembled
  into the same file: `assemble 0.10.0` appends them to the matching sections.
- Both scenes are labelled experimental and illustrative throughout, and the notes say their look
  is still being worked on, as Louis asked on 23 December 2026 (ship 0.10.0 first, quarry work
  continues to its quality standard).
- **One stale doc line fixed:** `docs/hillside-blast.md` said the Quarry Face was reachable only from
  the `hillsideblast` command; it is now also File ▸ New Quarry Face (Experimental).

## Checks

- `python3 Scripts/check-doc-links.py`: no broken links (it checks headings: a deliberately broken
  anchor was caught, then restored).
- `python3 Scripts/test-release-notes.py`: 5 tests OK. `release-notes.py check`: 0 fragments.
- Not built or run: no Swift or Metal was compiled here.

## Checked against the repository

- Only quarry and ridge files, the app's menu and window (`BombCADApp.swift`), the project window's
  terrain offer (`ProjectEditor.swift`), `Package.swift` resources and docs changed since `v0.9.0`;
  no solver or estimate code outside `Quarry/` changed. Worker protocol is still 19
  (`SweepWorkerProtocol.swift`), so "Macs on 0.7.2 to 0.10.0 can share work".
- The menu items and window title carry "(Experimental)" in the code, as the notes say.
- **Memory:** the 3.05 to 3.52 GB rise after the first fire was traced and cut by about 0.5 GB on
  12 November (`hillside-blast.md`, "Stage 3b"); the last measurement (stage 3e, 13 November) puts the
  peak at 3.45–3.48 GB for the face and 3.16–3.18 GB for the ridge. Later look stages were not
  re-measured for memory. The notes quote "at most about 3.5 GB" and "3.2 GB" and do not list it as
  an open problem. About 0.6 GB is the GPU driver's own memory, which sometimes doubles; that part
  remains untraced in the docs.

## Before releasing (for the Studio)

- Every quarry frame since stage 3 was made offscreen; nothing has been looked at on a real screen,
  and the on-screen frame rate is not measured (both in #153 and the docs). A short look on a screen
  before tagging would back the notes' wording.
- Read the limitations' list of what still looks wrong against #153 if more stages land first.
- Fill in the commit, check the build number (23 follows 0.9.0's 22) and "Eighteenth build".
