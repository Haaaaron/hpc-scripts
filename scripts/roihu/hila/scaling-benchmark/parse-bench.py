#!/usr/bin/env python3
"""
Parse scaling benchmark results from suN_gauge bench runs.

Walks bench/runs/bench_*/bench_output_*.txt, extracts BENCH_RESULT: and
BENCH_TIMER: lines, and prints:
  - A per-trajectory timing table (rows=ngpu, cols=backend)
  - A strong-scaling efficiency table (relative to 4-GPU baseline)
  - A weak-scaling efficiency table (relative to per-GPU volume baseline)
  - A CSV dump for plotting

Usage:
    python3 parse_bench.py [--runs-dir PATH] [--type strong|weak|both] [--csv OUTPUT.csv]

The --runs-dir defaults to the bench/runs/ directory next to this script.
"""

import argparse
import csv
import glob
import os
import re
import sys
from collections import defaultdict


LABELS = ["vanilla", "overlap", "ccl", "ccl_overlap", "shmem", "shmem_overlap"]
TIMERS = ["Updates", "Heatbath", "Staplesum", "MPI_post_rcv", "MPI_wait_rcv", "MPI_send"]


# ── parsing ──────────────────────────────────────────────────────────────────

def parse_kv(line):
    """Parse 'key=value key=value ...' tokens from a tagged log line."""
    return dict(m.groups() for m in re.finditer(r'(\w+)=([\w./x-]+)', line))


def load_results(runs_dir):
    """
    Returns two dicts keyed by (type, ngpu, label):
        results[(type, ngpu, label)] = {per_traj_s, updates_s, rc, lattice}
        timers[(type, ngpu, label, timer)] = total_s
    """
    results = {}
    timers = {}

    pattern = os.path.join(runs_dir, "bench_*", "bench_output_*.txt")
    files = sorted(glob.glob(pattern))

    if not files:
        sys.exit(f"No bench_output_*.txt files found under {runs_dir}\n"
                 f"(have jobs finished yet, and are results mutagen-synced?)")

    for path in files:
        with open(path) as f:
            for line in f:
                line = line.strip()

                if line.startswith("BENCH_RESULT:"):
                    kv = parse_kv(line)
                    key = (kv.get("type"), int(kv.get("ngpu", 0)), kv.get("label"))
                    results[key] = {
                        "per_traj_s": float(kv["per_traj_s"]) if kv.get("per_traj_s", "n/a") != "n/a" else None,
                        "updates_s":  float(kv["updates_s"])  if kv.get("updates_s",  "n/a") != "n/a" else None,
                        "rc":         int(kv.get("rc", -1)),
                        "lattice":    kv.get("lattice", "?"),
                        "status":     kv.get("status", ""),
                    }

                elif line.startswith("BENCH_TIMER:"):
                    kv = parse_kv(line)
                    tkey = (kv.get("type"), int(kv.get("ngpu", 0)), kv.get("label"), kv.get("timer"))
                    val = kv.get("total_s", "n/a")
                    timers[tkey] = float(val) if val != "n/a" else None

    return results, timers


# ── formatting ───────────────────────────────────────────────────────────────

def fmt(val, width=10, digits=3):
    if val is None:
        return f"{'n/a':>{width}}"
    return f"{val:>{width}.{digits}f}"


def print_table(title, rows, col_headers, row_headers, data, fmt_fn=None):
    """Generic ASCII table printer."""
    if fmt_fn is None:
        fmt_fn = lambda v, w: fmt(v, w)
    col_w = max(len(h) for h in col_headers) + 2
    row_w = max(len(str(r)) for r in row_headers) + 2

    print(f"\n{'─'*60}")
    print(title)
    print(f"{'─'*60}")
    header = f"{'':>{row_w}}" + "".join(f"{h:>{col_w}}" for h in col_headers)
    print(header)
    print("─" * len(header))
    for rh, row in zip(row_headers, rows):
        line = f"{str(rh):>{row_w}}"
        for val in row:
            line += fmt_fn(val, col_w)
        print(line)


# ── tables ───────────────────────────────────────────────────────────────────

def per_traj_table(results, scaling_type):
    ngpus = sorted({k[1] for k in results if k[0] == scaling_type})
    if not ngpus:
        return

    rows, row_hdrs = [], []
    for n in ngpus:
        row = []
        for lbl in LABELS:
            r = results.get((scaling_type, n, lbl))
            row.append(r["per_traj_s"] if r else None)
        rows.append(row)
        # include lattice size in row header for context
        sample = next((results[(scaling_type, n, l)] for l in LABELS
                       if (scaling_type, n, l) in results), None)
        lat = sample["lattice"] if sample else "?"
        row_hdrs.append(f"{n:3d} GPU  {lat}")

    print_table(
        f"Per-trajectory wall time [s]  ({scaling_type} scaling)",
        rows, LABELS, row_hdrs,
        results,
        fmt_fn=lambda v, w: fmt(v, w, 3),
    )


def efficiency_table(results, scaling_type, base_ngpu=4):
    ngpus = sorted({k[1] for k in results if k[0] == scaling_type})
    if not ngpus or base_ngpu not in ngpus:
        return

    rows, row_hdrs = [], []
    for n in ngpus:
        row = []
        for lbl in LABELS:
            base = results.get((scaling_type, base_ngpu, lbl))
            curr = results.get((scaling_type, n, lbl))
            if base and curr and base["per_traj_s"] and curr["per_traj_s"]:
                if scaling_type == "strong":
                    # ideal: time ∝ 1/N → efficiency = (base_t / curr_t) / (n / base_n)
                    ideal_speedup = n / base_ngpu
                    actual_speedup = base["per_traj_s"] / curr["per_traj_s"]
                    eff = actual_speedup / ideal_speedup
                else:
                    # weak: ideal constant time → efficiency = base_t / curr_t
                    eff = base["per_traj_s"] / curr["per_traj_s"]
                row.append(eff)
            else:
                row.append(None)
        rows.append(row)
        row_hdrs.append(f"{n:3d} GPU")

    title = (f"Strong-scaling parallel efficiency  (baseline {base_ngpu} GPU)"
             if scaling_type == "strong"
             else f"Weak-scaling efficiency  (baseline {base_ngpu} GPU, ideal=1.0)")
    print_table(title, rows, LABELS, row_hdrs, results,
                fmt_fn=lambda v, w: fmt(v, w, 3))


def timer_breakdown(results, timers, scaling_type, ngpu):
    """Show all-timer breakdown for one (type, ngpu) point."""
    print(f"\n{'─'*60}")
    print(f"Timer breakdown  ({scaling_type} scaling, {ngpu} GPU)")
    print(f"{'─'*60}")
    col_w = 12
    print(f"{'Timer':>20}" + "".join(f"{l:>{col_w}}" for l in LABELS))
    print("─" * (20 + col_w * len(LABELS)))
    for timer in TIMERS:
        row = f"{timer:>20}"
        for lbl in LABELS:
            val = timers.get((scaling_type, ngpu, lbl, timer))
            row += fmt(val, col_w)
        print(row)


# ── CSV export ────────────────────────────────────────────────────────────────

def write_csv(results, timers, path):
    rows = []
    for (stype, ngpu, lbl), r in sorted(results.items()):
        row = {
            "type":         stype,
            "ngpu":         ngpu,
            "label":        lbl,
            "lattice":      r["lattice"],
            "per_traj_s":   r["per_traj_s"],
            "updates_s":    r["updates_s"],
            "rc":           r["rc"],
        }
        for timer in TIMERS:
            row[f"timer_{timer}"] = timers.get((stype, ngpu, lbl, timer))
        rows.append(row)

    if not rows:
        return
    fieldnames = list(rows[0].keys())
    with open(path, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fieldnames)
        w.writeheader()
        w.writerows(rows)
    print(f"\nCSV written to {path}")


# ── main ─────────────────────────────────────────────────────────────────────

def main():
    script_dir = os.path.dirname(os.path.abspath(__file__))
    default_runs = os.path.join(script_dir, "runs")

    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--runs-dir", default=default_runs,
                   help=f"Directory containing bench_* run dirs (default: {default_runs})")
    p.add_argument("--type", choices=["strong", "weak", "both"], default="both")
    p.add_argument("--csv", metavar="PATH", help="Write results to CSV file")
    p.add_argument("--breakdown-ngpu", type=int, default=None,
                   help="Print full timer breakdown for this GPU count")
    args = p.parse_args()

    results, timers = load_results(args.runs_dir)

    if not results:
        sys.exit("No BENCH_RESULT lines found in output files.")

    types = (["strong", "weak"] if args.type == "both"
             else [args.type])

    for stype in types:
        per_traj_table(results, stype)
        efficiency_table(results, stype)

    if args.breakdown_ngpu is not None:
        for stype in types:
            timer_breakdown(results, timers, stype, args.breakdown_ngpu)

    if args.csv:
        write_csv(results, timers, args.csv)


if __name__ == "__main__":
    main()
