# Cloud report: distributed compute with M5 Pro Mac minis

Branch `cloud/distributed-minis`, from `main` at 540ce86b, 24 December 2026. Asked: with two M5 Pro
Mac minis (24 GB) arriving, perhaps four later, possibly with RDMA over Thunderbolt 5, where could
BombCAD's distributed compute go further.

## Done

- `docs/distributed-computing.md`: a new section, "M5 Pro Mac minis, December 2026", with the
  machines' published figures, what RDMA over Thunderbolt 5 needs (a direct cable; JACCL joins
  Macs as a full mesh, where four minis use every port and the Studio cannot join, or as a ring,
  which takes the Studio and four minis together), estimated
  throughput for two and four minis, what 24 GB holds, the estimated gain from splitting one run
  over RDMA, MLX training, and an order of work. Every speed in it is an estimate scaled from the
  M4 Max's measurements, and says so.
- `Scripts/remote.py` and `Scripts/check-affected.py`: `remote.json` takes `"hosts"`, more Macs
  after `"host"`. When the Studio's line is long, `make check-affected` asks them in order and the
  first free takes the build and tests; when none is free, it prints each one's reason and runs
  here. `--remote` prefers a free one, else waits for the first. `BOMBCAD_REMOTE_HOST` still names
  one Mac alone. Documented in `docs/continuous-integration.md`.

## Tests

- `python3 Scripts/test-check-affected.py`: 59 tests pass (5 new for several Macs).
- `python3 Scripts/test-remote.py`: 14 pass (1 new).
- `python3 Scripts/check-doc-links.py`: passes.
- No Swift or Metal was built or run; no Swift changed. The new host list has not been tried
  with a second Mac.

## Findings

- With mixed workers, `SweepSchedule` has one starting ratio for all (3.5), and a worker that
  fails a case (out of memory, say) takes no more cases in that sweep. A 24 GB mini given a large
  case would drop out. Suggested: a ratio per worker and a memory guard (not done: app code,
  needs the Mac to build and test).
- Corrected on 25 December: JACCL builds without MLX as a C++ library and supports a ring as well
  as a full mesh (Apple's WWDC26 session 233; JACCL's README in the MLX repository). Turning RDMA
  on is a System Settings switch in Apple's session, `rdma_ctl enable` in Recovery in MLX's and
  JACCL's documentation; the doc says to try Settings first.
- Splitting one air grid over four minis is estimated at 1.5 to 1.8 times the Studio on the
  0.125 m street at best, 1.9 to 2.4 times with the Studio in a ring with them. A ring costs a
  split run almost nothing against a mesh: slabs swap only with neighbours, and the time step's
  sum round five Macs takes roughly 0.1 ms, under 2% of a step. It pools 96 GB, enough for a whole district on about 2.3 m cells. It
  is the largest change on the list and is left as a proposal.
