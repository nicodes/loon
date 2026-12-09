"""Build and run the Loon and Ratatui benchmark programs interleaved, and print median tables.

    python benchmarks/run.py [--runs 5] [--cpus 14-15] [--filter text] [--loon-only] [--json out.json]

Each program prints name,median_ns,min_ns,max_ns,bytes per scenario (the median of 9 batches). This driver
runs each program --runs times, alternating Loon and Ratatui, pins them with taskset when available, and
reports the median across runs and the spread (max/min of the per-run medians).
"""
import argparse
import datetime
import platform
import json
import os
import shutil
import statistics
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRATCH = Path(os.environ.get("LOON_BENCH_DIR", ROOT / ".artifacts" / "bench"))


REFERENCES = {"ratatui": "0.30.0 (Cargo.lock, crossterm backend)", "unicode-width": "0.2 (Cargo.lock)"}


def capture(cmd):
    try:
        return subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True).stdout.strip()
    except OSError:
        return ""


def machine():
    try:
        cpu = next(line.split(":", 1)[1].strip() for line in open("/proc/cpuinfo") if line.startswith("model name"))
    except (OSError, StopIteration):
        cpu = platform.processor()
    return dict(cpu=cpu, logical_cpus=os.cpu_count(), os=platform.platform(), kernel=platform.release())


def compilers():
    return dict(goose=capture(["goose", "--version"]), cc=capture(["cc", "--version"]).splitlines()[:1],
                rustc=capture(["rustc", "--version"]))


def build_loon(output):
    subprocess.run(["goose", "build", "--offline", "benchmarks/bench.goose", "-o", str(output)], cwd=ROOT, check=True)


def build_ratatui():
    env = dict(os.environ, CARGO_TARGET_DIR=str(SCRATCH / "ratatui-target"))
    subprocess.run(["cargo", "build", "--release", "--quiet"], cwd=ROOT / "benchmarks/reference/ratatui", env=env, check=True)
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
    parser.add_argument("--record", action="store_true", help="write benchmarks/results/<date>-<version>.json")
    parser.add_argument("--version", default="")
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
    target = args.json
    if args.record:
        version = args.version or capture(["git", "describe", "--tags", "--abbrev=0"])
        target = str(ROOT / "benchmarks" / "results" / f"{datetime.date.today().isoformat()}-{version}.json")
        Path(target).parent.mkdir(exist_ok=True)
    if target:
        for name, row in result.items():
            for side in row:
                row[side]["raw_ns"] = samples[side][name]
        Path(target).write_text(json.dumps(dict(
            project="loon", version=args.version or None, commit=capture(["git", "rev-parse", "HEAD"]),
            date=datetime.date.today().isoformat(), pinning=args.cpus or "none", runs=args.runs, machine=machine(),
            compilers=compilers(), references=REFERENCES, results=result), indent=1))


if __name__ == "__main__":
    sys.exit(main())
