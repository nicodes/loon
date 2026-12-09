# Loon benchmarks

`mise run bench` builds the same deterministic scenes with Loon and with Ratatui 0.30 (crossterm backend) and prints the median of nine timing batches per scenario. Benchmarks never run in `mise run test`.

- `bench.goose` is the Loon program (`goose build`). `reference/ratatui` is a development-only Rust crate, locked by `Cargo.lock` (Ratatui 0.30.0, unicode-width 0.2), built into the git-ignored `.artifacts/bench`.
- Scenes: styled text grids (80x24, 300x100, CJK), diff and present at 0, 1, 10 and 100 percent changed rows, full first-frame encode, paragraph wrapping and `text_width` on ASCII, CJK and combining text, table, list and chart widgets, and the pixel surface modes (Loon only; Ratatui has no pixel surface).
- `run.py` builds both, pins them (`--cpus 10-12` or `BENCH_CPUS`), alternates Loon and Ratatui for `--runs` runs and reports the median across runs with min and max. `--loon-binary PATH` reuses a prebuilt Loon program, which is how two Loon builds are compared A/B. `--record` writes `results/<date>-<version>.json` with the machine, kernel, compiler and reference versions, commit, pinning, raw runs and medians.
- Loon and Ratatui style codes differ, so output byte counts match only by coincidence of the scene.
- The machine is shared in practice: compare medians of interleaved runs, and treat differences under about 10 percent as noise.

Results are committed for each release under `results/`; the documentation site's Benchmarks page is written from the newest one.
