#!/usr/bin/env python3
"""Plot the suN_gauge comm-backend comparison from run-backend-comparison.sh.

Usage:
    python3 plot-comparison.py bkcompare_<jobid>/timings.csv [out.png]

Reads the CSV (columns: backend, wall_s, updates_total_s, updates_per_traj_s,
staplesum_per_call_ms, comm_selftest_s, status) and writes a grouped bar chart
comparing wall time, per-trajectory update time, and staplesum (comm) per-call
time across the six backends. Rows whose status != OK are skipped.
"""
import sys, csv

def main():
    if len(sys.argv) < 2:
        sys.exit("usage: plot-comparison.py timings.csv [out.png]")
    csvf = sys.argv[1]
    png = sys.argv[2] if len(sys.argv) > 2 else "comparison.png"

    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import numpy as np

    rows = [r for r in csv.DictReader(open(csvf)) if r.get("status") == "OK"]
    if not rows:
        sys.exit("no OK rows in " + csvf)
    labels = [r["backend"] for r in rows]
    wall   = [float(r["wall_s"]) for r in rows]
    upd_ms = [float(r["updates_per_traj_s"]) * 1000 for r in rows]   # -> ms
    stap   = [float(r["staplesum_per_call_ms"]) for r in rows]

    x = np.arange(len(labels)); w = 0.27
    fig, ax = plt.subplots(figsize=(11, 5))
    ax.bar(x - w, wall,   w, label="wall time (s)")
    ax.bar(x,     upd_ms, w, label="updates / trajectory (ms)")
    ax.bar(x + w, stap,   w, label="staplesum / call (ms)")
    ax.set_xticks(x); ax.set_xticklabels(labels, rotation=20, ha="right")
    ax.set_ylabel("time")
    ax.set_title("suN_gauge communication-backend comparison")
    ax.legend()
    for i, v in enumerate(wall):
        ax.text(i - w, v, f"{v:.1f}", ha="center", va="bottom", fontsize=8)
    fig.tight_layout()
    fig.savefig(png, dpi=120)
    print("wrote", png)

if __name__ == "__main__":
    main()
