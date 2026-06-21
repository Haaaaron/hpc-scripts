#!/bin/bash -l
#SBATCH --job-name=suN_bkcompare
#SBATCH --account=project_2017849
#SBATCH --partition=gputest
#SBATCH --time=00:15:00
#SBATCH --nodes=2
#SBATCH --ntasks-per-node=4
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:4
#SBATCH -o ./slurm_output_bkcompare_%j.txt
#SBATCH -e ./slurm_errors_bkcompare_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes
#
# Run every suN_gauge communication-backend binary on an identical workload and
# collect HILA's timers into one comparison table + CSV (+ bar chart if
# matplotlib is available). Expects the 6 binaries in ./build/:
#   suN_gauge_{mpi,nccl,nvshmem}{,_overlap}
#
# Tunables (env): NTRAJ (default 30), LSIZE (default "100,100,100,32"),
#                 BETA (default 8).  Submit from the suN_gauge dir:
#   sbatch run-backend-comparison.sh
#   NTRAJ=100 sbatch run-backend-comparison.sh

module load gcc openmpi cuda nccl
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}

NVSHMEM_LIB="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem/lib"
HPCX_OMPI_DIR="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/hpcx/hpcx-2.25.1/ompi"
base_ld_library_path="$LD_LIBRARY_PATH"

NTRAJ=${NTRAJ:-30}
LSIZE=${LSIZE:-100,100,100,32}
BETA=${BETA:-8}

BINDIR="$(pwd)/build"
RUNROOT="$(pwd)/bkcompare_${SLURM_JOB_ID}"
mkdir -p "$RUNROOT"
CSV="$RUNROOT/timings.csv"
echo "backend,wall_s,updates_total_s,updates_per_traj_s,staplesum_per_call_ms,comm_selftest_s,status" > "$CSV"

# label : binary name (in ./build)
VARIANTS="mpi mpi_overlap nccl nccl_overlap nvshmem nvshmem_overlap"

run_one() {
    local label=$1
    local bin="$BINDIR/suN_gauge_$label"
    local d="$RUNROOT/$label"
    mkdir -p "$d"
    if [ ! -x "$bin" ]; then echo "$label,,,,,,MISSING_BINARY" >> "$CSV"; echo ">>> $label: binary $bin not found, skipping"; return; fi

    # identical cold-start workload (nonexistent config => U=1, no checkpoint)
    cat > "$d/parameters" <<PARAM
lattice size                   $LSIZE
beta                           $BETA
delta beta fraction            0
overrelax steps                4
updates in trajectory          1
trajectories                   $NTRAJ
thermalization                 0
random seed                    12345
traj/saved                     100000
config name                    cold_does_not_exist
PARAM

    # per-backend launch env (nvshmem links HPCX MPI + NVSHMEM)
    local ld="$base_ld_library_path" extra=""
    case "$label" in
        *nvshmem*)
            ld="$HPCX_OMPI_DIR/lib:$NVSHMEM_LIB:$base_ld_library_path"
            extra="export OPAL_PREFIX=\"$HPCX_OMPI_DIR\"
export NVSHMEM_SYMMETRIC_SIZE=2G" ;;
        *nccl*)
            ld="$NVSHMEM_LIB:$base_ld_library_path" ;;   # harmless; nccl from module
    esac
    local wrap="$d/wrap.sh"
    cat > "$wrap" <<EOF
#!/bin/bash
export LD_LIBRARY_PATH="$ld"
$extra
export PATH="$PATH"
export OMP_NUM_THREADS="$OMP_NUM_THREADS"
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
exec "$bin"
EOF
    chmod +x "$wrap"

    echo ""
    echo "--- running $label ($NTRAJ trajectories, $LSIZE) ---"
    local t0=$(date +%s.%N)
    timeout 300 srun --chdir="$d" "$wrap" > "$d/out.txt" 2>&1
    local rc=$?
    local out="$d/out.txt"

    # parse HILA timers (line format: "Name : total count per_call unit frac")
    local wall=$(grep -aoE "run time [0-9.]+s" "$out" | tail -1 | grep -oE "[0-9.]+")
    local up_tot=$(awk '/^Updates/{print $3; exit}' "$out")
    local up_pc=$(awk '/^Updates/{print $5; exit}' "$out")
    local sp_pc=$(awk '/^Staplesum/{u=$6; v=$5; if(u=="s")v=v*1000; print v; exit}' "$out")  # -> ms
    local self=$(grep -aoE "Communication tests done - time [0-9.]+s" "$out" | grep -oE "[0-9.]+" | tail -1)
    local status=OK
    if [ $rc -eq 124 ]; then status=HANG; elif ! grep -qa "^MEAS" "$out"; then status="FAIL(rc=$rc)"; fi

    echo "$label,${wall:-NA},${up_tot:-NA},${up_pc:-NA},${sp_pc:-NA},${self:-NA},$status" >> "$CSV"
    echo "    status=$status wall=${wall}s  updates/traj=${up_pc}s  staplesum/call=${sp_pc}ms"
}

echo "=========================================================="
echo "suN_gauge comm-backend comparison  job $SLURM_JOB_ID  $(date)"
echo "nodes=$SLURM_NNODES tasks=$SLURM_NTASKS  lattice=$LSIZE  ntraj=$NTRAJ"
echo "=========================================================="
for v in $VARIANTS; do run_one "$v"; done

echo ""
echo "================= COMPARISON CHART ========================"
# pretty ASCII table from the CSV
awk -F, 'NR==1{next}
  { rows[NR]=$0 }
  END{
    printf "%-16s %10s %12s %14s %16s %12s %-10s\n","backend","wall(s)","upd_tot(s)","upd/traj(s)","staple/call(ms)","selftest(s)","status";
    printf "%s\n","---------------------------------------------------------------------------------------------------";
  }' "$CSV"
awk -F, 'NR>1{printf "%-16s %10s %12s %14s %16s %12s %-10s\n",$1,$2,$3,$4,$5,$6,$7}' "$CSV"
echo "=========================================================="
echo "CSV: $CSV"

# optional bar chart (wall + updates/traj) if matplotlib is importable
python3 - "$CSV" "$RUNROOT/comparison.png" <<'PY' 2>/dev/null && echo "chart: $RUNROOT/comparison.png" || echo "(matplotlib not available -- CSV/table only; run plot-comparison.py elsewhere)"
import sys, csv
csvf, png = sys.argv[1], sys.argv[2]
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
labels, wall, upd = [], [], []
for r in csv.DictReader(open(csvf)):
    if r["status"]!="OK": continue
    labels.append(r["backend"])
    wall.append(float(r["wall_s"]))
    upd.append(float(r["updates_per_traj_s"]))
import numpy as np
x = np.arange(len(labels)); w=0.38
fig, ax = plt.subplots(figsize=(10,5))
ax.bar(x-w/2, wall, w, label="wall time (s)")
ax.bar(x+w/2, [u*100 for u in upd], w, label="updates/traj (s) ×100")
ax.set_xticks(x); ax.set_xticklabels(labels, rotation=20, ha="right")
ax.set_ylabel("seconds"); ax.set_title("suN_gauge communication-backend comparison")
ax.legend(); fig.tight_layout(); fig.savefig(png, dpi=120)
PY
