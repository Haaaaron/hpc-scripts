#!/usr/bin/env python3
"""
Parse env-var tuning sweep results from suN_gauge tune runs.

Walks bench/tune/tune_*/tune_output_*.txt, extracts TUNE_RESULT: and
TUNE_TIMER: lines, and prints per-backend ranked tables showing each
experiment's per-trajectory time relative to the baseline experiment.

Usage:
    python3 parse_tune.py [--tune-dir PATH] [--backend mpi|nccl|shmem]
                         [--csv PATH] [--top N]

The --tune-dir defaults to the bench/tune/ directory next to this script.
"""

import argparse
import csv
import glob
import os
import re
import sys
from collections import defaultdict


TIMERS = ["Updates", "Staplesum", "MPI_wait_rcv", "MPI_post_rcv"]


# ── parsing ───────────────────────────────────────────────────────────────────

def parse_kv(line):
    """Parse 'key=value key=value ...' tokens from a tagged log line."""
    return dict(m.groups() for m in re.finditer(r'(\w+)=([\w./x-]+)', line))


def load_results(tune_dir):
    """
    Returns two dicts:
        results[(backend, ngpu, exp)] = {per_traj_s, rc, lattice, label}
        timers[(backend, ngpu, exp, timer)] = total_s
    """
    results = {}
    timers = {}

    pattern = os.path.join(tune_dir, "tune_*", "tune_output_*.txt")
    files = sorted(glob.glob(pattern))

    if not files:
        sys.exit(f"No tune_output_*.txt files found under {tune_dir}\n"
                 f"(have jobs finished and results mutagen-synced?)")

    for path in files:
        with open(path) as f:
            for line in f:
                line = line.strip()

                if line.startswith("TUNE_RESULT:"):
                    kv = parse_kv(line)
                    key = (kv.get("backend"), int(kv.get("ngpu", 0)), kv.get("exp"))
                    results[key] = {
                        "per_traj_s": float(kv["per_traj_s"]) if kv.get("per_traj_s", "n/a") != "n/a" else None,
                        "rc":         int(kv.get("rc", -1)),
                        "lattice":    kv.get("lattice", "?"),
                        "label":      kv.get("label", "?"),
                    }

                elif line.startswith("TUNE_TIMER:"):
                    kv = parse_kv(line)
                    tkey = (kv.get("backend"), int(kv.get("ngpu", 0)),
                            kv.get("exp"), kv.get("timer"))
                    val = kv.get("total_s", "n/a")
                    timers[tkey] = float(val) if val != "n/a" else None

    return results, timers


# ── formatting ────────────────────────────────────────────────────────────────

def fmt_s(val, width=10, digits=3):
    if val is None:
        return f"{'n/a':>{width}}"
    return f"{val:>{width}.{digits}f}"


def fmt_pct(val, width=12):
    if val is None:
        return f"{'n/a':>{width}}"
    sign = "+" if val >= 0 else ""
    return f"{sign}{val:.1f}%".rjust(width)


# ── per-backend table ─────────────────────────────────────────────────────────

def print_backend_table(backend, results, timers, top_n=None):
    # Collect all (ngpu, exp) keys for this backend
    keys = [(k[1], k[2]) for k in results if k[0] == backend]
    if not keys:
        return

    # Use the most common ngpu value (handles multiple ngpu runs gracefully)
    from collections import Counter
    ngpu = Counter(k[0] for k in keys).most_common(1)[0][0]
    exps = [k[1] for k in keys if k[0] == ngpu]

    # Sort by per_traj_s ascending (fastest first); put n/a at end
    def sort_key(exp):
        r = results.get((backend, ngpu, exp))
        val = r["per_traj_s"] if r else None
        return (val is None, val or 0)

    exps_sorted = sorted(exps, key=sort_key)
    if top_n:
        exps_sorted = exps_sorted[:top_n]

    # Get baseline per_traj_s for vs_baseline column
    baseline_t = None
    br = results.get((backend, ngpu, "baseline"))
    if br:
        baseline_t = br["per_traj_s"]

    # Column widths
    exp_w = max(len(e) for e in exps_sorted) + 2
    sample = results.get((backend, ngpu, exps_sorted[0]), {})
    label = sample.get("label", "?")
    lattice = sample.get("lattice", "?")

    print(f"\n{'─'*70}")
    print(f"Tuning results: {backend} backend  ({label}, {ngpu} GH200, {lattice})")
    print(f"{'─'*70}")
    header = (f"{'Experiment':<{exp_w}}"
              f"{'per_traj_s':>12}"
              f"{'vs_baseline':>13}"
              f"{'MPI_wait_s':>12}"
              f"{'Staplesum_s':>13}")
    print(header)
    print("─" * len(header))

    for exp in exps_sorted:
        r = results.get((backend, ngpu, exp))
        pt = r["per_traj_s"] if r else None

        if baseline_t and pt:
            delta_pct = (pt - baseline_t) / baseline_t * 100
        else:
            delta_pct = None

        mpi_wait = timers.get((backend, ngpu, exp, "MPI_wait_rcv"))
        stap     = timers.get((backend, ngpu, exp, "Staplesum"))

        row = (f"{exp:<{exp_w}}"
               f"{fmt_s(pt, 12, 4)}"
               f"{fmt_pct(delta_pct, 13)}"
               f"{fmt_s(mpi_wait, 12, 3)}"
               f"{fmt_s(stap, 13, 3)}")
        print(row)


# ── CSV export ────────────────────────────────────────────────────────────────

def write_csv(results, timers, path):
    rows = []
    for (backend, ngpu, exp), r in sorted(results.items()):
        br = results.get((backend, ngpu, "baseline"))
        baseline_t = br["per_traj_s"] if br else None
        pt = r["per_traj_s"]
        delta_pct = (pt - baseline_t) / baseline_t * 100 if (baseline_t and pt) else None
        row = {
            "backend":     backend,
            "ngpu":        ngpu,
            "exp":         exp,
            "label":       r["label"],
            "lattice":     r["lattice"],
            "per_traj_s":  pt,
            "vs_baseline": delta_pct,
            "rc":          r["rc"],
        }
        for timer in TIMERS:
            row[f"timer_{timer}"] = timers.get((backend, ngpu, exp, timer))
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
    default_tune = os.path.join(script_dir, "tune")

    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--tune-dir", default=default_tune,
                   help=f"Directory containing tune_* run dirs (default: {default_tune})")
    p.add_argument("--backend", choices=["mpi", "nccl", "shmem"],
                   help="Restrict output to one backend (default: all)")
    p.add_argument("--csv", metavar="PATH", help="Write results to CSV file")
    p.add_argument("--top", type=int, metavar="N", default=None,
                   help="Show only the top N experiments per backend (fastest first)")
    args = p.parse_args()

    results, timers = load_results(args.tune_dir)

    if not results:
        sys.exit("No TUNE_RESULT lines found in output files.")

    backends = sorted({k[0] for k in results})
    if args.backend:
        backends = [args.backend]

    for backend in backends:
        print_backend_table(backend, results, timers, top_n=args.top)

    if args.csv:
        write_csv(results, timers, args.csv)


if __name__ == "__main__":
    main()
