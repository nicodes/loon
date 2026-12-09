"""Build and run the Loon and Ratatui benchmark programs interleaved, and print median tables.

    python tools/bench/run.py [--runs 5] [--cpus 14-15] [--filter text] [--loon-only] [--json out.json]

Each program prints name,median_ns,min_ns,max_ns,bytes per scenario (the median of 9 batches). This driver
runs each program --runs times, alternating Loon and Ratatui, pins them with taskset when available, and
reports the median across runs and the spread (max/min of the per-run medians).
"""
import argparse
import json
import os
import shutil
import statistics
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRATCH = Path(os.environ.get("LOON_BENCH_DIR", ROOT / ".artifacts" / "bench"))


def build_loon(output):
    subprocess.run(["goose", "build", "--offline", "tools/bench/bench.goose", "-o", str(output)], cwd=ROOT, check=True)


def build_ratatui():
    env = dict(os.environ, CARGO_TARGET_DIR=str(SCRATCH / "ratatui-target"))
    subprocess.run(["cargo", "build", "--release", "--quiet"], cwd=ROOT / "tools/bench/ratatui", env=env, check=True)
    return SCRATCH / "ratatui-target/release/loon-bench-ratatui"


def run(binary, cpus, filter_text):
    command = [str(binary)] + ([filter_text] if filter_text else [])
    if cpus and shutil.which("taskset"):
        command = ["taskset", "-c", cpus] + command
    out = subprocess.run(command, check=True, capture_output=True, text=True).stdout
    rows = {}
    for line in out.splitlines():
        name, median, low, high, size = line.split(",")
        rows[name] = (int(median), int(size))
    return rows


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--cpus", default=os.environ.get("BENCH_CPUS", ""))
    parser.add_argument("--filter", default="")
    parser.add_argument("--loon-only", action="store_true")
    parser.add_argument("--loon-binary")
    parser.add_argument("--json")
    args = parser.parse_args()
    SCRATCH.mkdir(parents=True, exist_ok=True)
    loon = Path(args.loon_binary) if args.loon_binary else SCRATCH / "loon-bench"
    if not args.loon_binary:
        build_loon(loon)
    ratatui = None if args.loon_only else build_ratatui()
    samples = {"loon": {}, "ratatui": {}}
    sizes = {"loon": {}, "ratatui": {}}
    for _ in range(args.runs):
        for side, binary in (("loon", loon), ("ratatui", ratatui)):
            if binary is None:
                continue
            for name, (median, size) in run(binary, args.cpus, args.filter).items():
                samples[side].setdefault(name, []).append(median)
                sizes[side][name] = size
    names = list(samples["loon"])
    print(f"| scenario | Loon us | spread | Ratatui us | spread | Loon / Ratatui | Loon bytes | Ratatui bytes |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    result = {}
    for name in names:
        row = {}
        for side in ("loon", "ratatui"):
            values = samples[side].get(name)
            if values:
                row[side] = {"median_ns": statistics.median(values), "min_ns": min(values), "max_ns": max(values),
                             "bytes": sizes[side][name]}
        result[name] = row
        def cell(side):
            if side not in row:
                return "-", "-"
            r = row[side]
            return f"{r['median_ns'] / 1000:.1f}", f"{r['min_ns'] / 1000:.1f}-{r['max_ns'] / 1000:.1f}"
        l, ls = cell("loon")
        r, rs = cell("ratatui")
        ratio = f"{row['loon']['median_ns'] / row['ratatui']['median_ns']:.2f}" if "ratatui" in row else "-"
        lb = row["loon"]["bytes"] or ""
        rb = row.get("ratatui", {}).get("bytes", "") or ""
        print(f"| {name} | {l} | {ls} | {r} | {rs} | {ratio} | {lb} | {rb} |")
    if args.json:
        Path(args.json).write_text(json.dumps(result, indent=1))


if __name__ == "__main__":
    sys.exit(main())
