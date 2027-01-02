.PHONY: xcode build build-strict app app-smoke run test test-core release-smoke lint format icons ifc-converter ci-test check check-light check-remote check-anywhere check-affected ship test-impact release-check release perf perf-compare build-dir build-folder clean-build

CONFIGURATION ?= release
# Tests settle many throwaway structures; on the Studio keep their settle cache on StudioData,
# not in ~/Library/Caches on the boot disk (it filled its 4 GB budget there in a day).
ifneq ($(wildcard /Volumes/StudioData/bombcad),)
export BOMBCAD_DATA ?= /Volumes/StudioData/bombcad
export BOMBCAD_SETTLE_CACHE ?= /Volumes/StudioData/bombcad/settle-cache
endif

# This checkout's build folder (Scripts/build-dir.py): on the Studio, $BOMBCAD_DATA/builds/<checkout>,
# which .build links to, so that worktrees' builds stay off the boot disk; elsewhere .build itself.
# Every target that builds links it first; a bare `swift build` or `swift test` then uses it too.
build-dir:
	@python3 Scripts/build-dir.py path

build-folder:
	@python3 Scripts/build-dir.py path >/dev/null

# This checkout's build removed, wherever it is (not `rm -rf .build`, which drops only the link).
clean-build:
	@python3 Scripts/build-dir.py clean

build: build-folder
	swift build

# The package and its tests built, failing on any compiler warning in its own code (see
# Scripts/build-strict.py); what the checks build with.
build-strict:
	python3 Scripts/build-strict.py

icons:
	swift Scripts/make-icon.swift

app:
	bash Scripts/build-app.sh "$(CONFIGURATION)"

# An Xcode project for working on the source (Xcode/project.yml; needs `brew install xcodegen`).
xcode:
	xcodegen --spec Xcode/project.yml

run: app
	open dist/BombCAD.app

# The packaged app run headless from inside its bundle, as a downloaded copy starts: its resource
# bundles all there and the solver built from them.
app-smoke: app
	python3 Scripts/release.py smoke dist/BombCAD.app

ifc-converter:
	python3 Scripts/prepare-ifc-converter.py

# Keep the wall-clock playback bound unchanged and measure it without unrelated
# main-actor/GPU test work. The second invocation runs every other test exactly once.
PLAYBACK_TIMING_TEST := BombCADTests[.]SimulationModelTests/pacedPlayback

test: build-folder ifc-converter
	swift test --filter '$(PLAYBACK_TIMING_TEST)'
	swift test --skip '$(PLAYBACK_TIMING_TEST)'

# The core target alone: the solvers' tests, a few minutes on the CI mini. The application's
# tests, which take most of `make test`, are left to the full check.
test-core: build-folder ifc-converter
	swift test --filter '(BlastModelTests|BlastCoreTests)\.'

# The solvers built as a release is, run for a few seconds each: solid and shell elements, bars
# that slip and base connections. `swift test` builds for debugging, and the optimiser has
# miscompiled code that ran correctly there. Then the packaged app, run from inside its bundle.
release-smoke: build-folder
	swift build -c release --product blastbench
	.build/release/blastbench shear --layers 12
	.build/release/blastbench shear --layers 12 --bond pullout
	.build/release/blastbench slab --shells 1
	.build/release/blastbench anchorage --standoff 25 --bases clamped,dowelled,soil,footing --time 0.05
	.build/release/blastbench anchorage --shells --standoff 25 --bases clamped,soil --time 0.05
	$(MAKE) app-smoke

lint:
	swift format lint --strict --recursive Package.swift Sources Tests Scripts

format:
	swift format format --in-place --recursive Package.swift Sources Tests Scripts

# The scripts' own tests, the documents' relative links and anchors (check-doc-links.py), the
# GPU structs' layouts on the Swift and Metal sides (check-shader-mirrors.py), and no wall-clock
# bounds in the tests (check-test-deadlines.py).
ci-test:
	python3 -I Scripts/cuda/test_backend.py
	python3 Scripts/test-release.py
	python3 Scripts/test-nightly.py
	python3 Scripts/test-remote.py
	python3 Scripts/test-nightly-suspects.py
	python3 Scripts/test-build-strict.py
	python3 Scripts/test-build-dir.py
	python3 Scripts/test-concrete-matrix.py
	python3 Scripts/test-update-homebrew-tap.py
	python3 Scripts/test-check-affected.py
	python3 Scripts/test-ship.py
	python3 Scripts/test-release-notes.py
	python3 Scripts/test-check-shader-mirrors.py
	python3 Scripts/test-check-test-deadlines.py
	python3 Scripts/calibration/test-calibration.py
	python3 Scripts/test-remote-sweep.py
	python3 Scripts/split/test-split.py
	python3 Scripts/split/test-solver-split.py
	python3 Scripts/split/test-narrow-access.py
	python3 Scripts/reference/test-kingery-bulmash.py
	python3 Scripts/footing-bed/test-bed-replica.py
	python3 Scripts/reference/test-sdof.py
	python3 Scripts/reference/test-plates.py
	python3 Scripts/reference/test-fixed-supports-yield.py
	python3 Scripts/reference/test-blast1d.py
	python3 Scripts/reference/test-planar-euler.py
	python3 Scripts/reference/test-long-range.py
	python3 Scripts/reference/test-compare.py
	python3 Scripts/protective/test-protective.py
	python3 Scripts/test-analytic-oracles.py
	python3 -I Scripts/open-benchmark/test_score.py
	python3 -I Scripts/open-benchmark/test_decks.py
	python3 -I Scripts/ml/test-remote-train.py
	python3 -I Scripts/ml/test-field-runs.py
	python3 Scripts/ml/test-field-model.py
	python3 Scripts/ml/test-corpus.py
	python3 Scripts/check-doc-links.py
	python3 Scripts/check-shader-mirrors.py
	python3 Scripts/check-test-deadlines.py

check: lint build-strict test ci-test

# What CI runs on each push to main, as a backstop to the full check run before pushing: about
# 15 to 20 minutes on the mini. The full check runs nightly and by hand (see
# docs/continuous-integration.md).
check-light: lint ci-test build-strict test-core release-smoke

# The same checks on the shared CI Mac, or on whichever of the two is quieter; TARGET picks
# another target. See docs/continuous-integration.md.
TARGET ?= check

check-remote:
	python3 Scripts/remote.py check $(TARGET)

check-anywhere:
	python3 Scripts/remote.py anywhere $(TARGET)

# The pre-push check sized to the change (Scripts/check-affected.py): documents and scripts get
# lint and ci-test; code the suites that executed it, by the test-impact map; the solvers' core
# those suites and the digests, bit for bit against the merge base; the package's pins the full
# check. ARGS=--full forces the full check.
check-affected:
	python3 Scripts/check-affected.py $(ARGS)

# Land this branch on main (Scripts/ship.py): format, lint, build-strict, check-affected, fetch,
# rebase, the diff check and the push to main, each step's exit status checked. ARGS takes
# --dry-run, --remote, --local, --full or --allow-reverts.
ship:
	python3 Scripts/ship.py $(ARGS)

# The test-impact map at HEAD (Scripts/test-impact.py): a coverage build, then each suite alone,
# the suites under gpu-slot. Nightly on the mini, straight after the full check (about 35 minutes
# there); the last three are kept.
test-impact:
	python3 Scripts/test-impact.py build $(ARGS)

# The standard performance list (Scripts/perf/run-standard.py): waits for a quiet window (no
# other gpu-slot holder, load under 8, swap steady; five hours at most), runs each scenario twice
# in gpu-slot and appends to Benchmarks/perf/history.jsonl. On the Studio, weekly and after
# anything that touches the solver's speed. ARGS takes --now, --only ids, --wait-from HH:MM.
perf:
	python3 Scripts/perf/run-standard.py $(ARGS)

# Each scenario's latest figure against its previous one; more than 10% slower is flagged.
perf-compare:
	python3 Scripts/perf/compare.py $(ARGS)

release-check:
	python3 Scripts/release.py check

release:
	python3 Scripts/release.py prepare
