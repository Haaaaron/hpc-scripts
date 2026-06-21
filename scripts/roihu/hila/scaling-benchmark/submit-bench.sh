#!/usr/bin/env bash
# Scaling benchmark submission driver for suN_gauge on Roihu.
#
# Creates one run directory per (type, gpu_count), writes a parameters file
# and a self-contained batch.sh into each, then submits to Slurm.
#
# Usage:
#   ./submit_bench.sh [--type strong|weak|both] [--gpus "4 8 16 32 64"] [--dryrun]
#
# Output layout:
#   bench/runs/bench_{strong,weak}_N{NNN}/
#       parameters          -- HILA parameters file for this lattice/N config
#       batch.sh            -- Slurm job script (auto-submitted)
#       bench_output_*.txt  -- Slurm stdout (appears after job runs)
#       bench_errors_*.txt  -- Slurm stderr
#       output/             -- per-binary raw HILA log files
#
# Results are read back by parse_bench.py once jobs finish.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(dirname "$SCRIPT_DIR")"    # applications/suN_gauge/
RUNS_DIR="$SCRIPT_DIR/runs"

# ──────────────────────────────────────────────────────────────────────────────
# Tunable constants — adjust before launching a sweep
# ──────────────────────────────────────────────────────────────────────────────

ACCOUNT="<project>"
GPUS_PER_NODE=4
CPUS_PER_TASK=72

# Strong scaling: single fixed lattice, vary GPU count.
# All dimensions must be divisible by the decomposition factors HILA will pick
# for the largest GPU count.  128^3 x 64 with up to 64 GPUs: HILA can
# decompose as e.g. 4x4x4x1 (local 32^3 x 64) or 4x4x2x2 (32^2 x 64 x 32),
# both valid.  Per-GPU volume at 4 GPUs: ~16.7M sites (~9.6 GB for SU(3)).
STRONG_LATTICE=(128 128 128 64)
STRONG_GPU_COUNTS=(4 8 16 32 64)

# Weak scaling: keep this volume per GPU; dimensions are expanded in order
# x→y→z→t→x→... doubling one at a time.  Requires GPU counts that are powers
# of 2.  Per-GPU volume: 32^4 = 1M sites (~576 MB for SU(3)).
WEAK_BASE=(32 32 32 32)
WEAK_GPU_COUNTS=(4 8 16 32 64)

# Benchmark run parameters.  No thermalization (fresh start every binary),
# no checkpoint saves (traj/saved set astronomically high).
BENCH_TRAJECTORIES=50
BENCH_THERMALIZATION=0
BENCH_TRAJ_SAVED=1000000
BENCH_BETA=8          # match production beta for representative heatbath cost
BENCH_SEED=42

# Per-binary timeout (seconds): long enough for the largest lattice at 4 GPUs,
# short enough to not burn the whole job on a hang.
BINARY_TIMEOUT=600

# ──────────────────────────────────────────────────────────────────────────────
# Argument parsing
# ──────────────────────────────────────────────────────────────────────────────

SCALING_TYPE="both"
DRYRUN=0
declare -a CUSTOM_GPUS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --type)  SCALING_TYPE="$2"; shift 2 ;;
        --gpus)  IFS=' ' read -ra CUSTOM_GPUS <<< "$2"; shift 2 ;;
        --dryrun) DRYRUN=1; shift ;;
        -h|--help)
            sed -n '2,12p' "${BASH_SOURCE[0]}"  # print usage block
            exit 0 ;;
        *) echo "Unknown argument: $1"; exit 1 ;;
    esac
done

# ──────────────────────────────────────────────────────────────────────────────
# Helpers
# ──────────────────────────────────────────────────────────────────────────────

# Expand a base per-GPU lattice to N GPUs total by doubling dims in order
# x→y→z→t→x→...  N must be a power of 2.
weak_lattice() {
    local n=$1
    local -a dims=("${WEAK_BASE[@]}")
    local factor=1 dim=0
    while (( factor < n )); do
        (( dims[dim] *= 2 ))
        (( factor *= 2 ))
        (( dim = (dim + 1) % 4 ))
    done
    echo "${dims[@]}"
}

num_nodes()     { echo $(( ($1 + GPUS_PER_NODE - 1) / GPUS_PER_NODE )); }
ntasks_per_node() { (( $1 < GPUS_PER_NODE )) && echo "$1" || echo "$GPUS_PER_NODE"; }

partition_for() {
    # gputest has 4 nodes (rg[1101-1102,2101,3101]) so 2-node jobs are fine there.
    (( $1 <= 8 )) && echo "gputest" || echo "gpumedium"
}
time_limit_for() {
    (( $1 <= 8 )) && echo "00:15:00" || echo "01:00:00"
}

# ──────────────────────────────────────────────────────────────────────────────
# Parameters file
# ──────────────────────────────────────────────────────────────────────────────

make_parameters() {
    local lx=$1 ly=$2 lz=$3 lt=$4
    cat <<EOF
lattice size                   ${lx},${ly},${lz},${lt}
beta                           ${BENCH_BETA}
delta beta fraction            0
overrelax steps                4
updates in trajectory          1
trajectories                   ${BENCH_TRAJECTORIES}
thermalization                 ${BENCH_THERMALIZATION}
random seed                    ${BENCH_SEED}
traj/saved                     ${BENCH_TRAJ_SAVED}
config name                    config
EOF
}

# ──────────────────────────────────────────────────────────────────────────────
# Batch script (generated per run dir, submitted as-is)
# ──────────────────────────────────────────────────────────────────────────────
# Variables dollar-sign-expanded at generation time:  $ngpu, $type, $ACCOUNT,
#   etc. — these are known at submit time.
# Variables escaped with \$:  $SLURM_*, $LD_LIBRARY_PATH, etc. — must survive
#   until the job runs on the cluster.

make_batch_script() {
    local run_dir=$1 ngpu=$2 type=$3 lx=$4 ly=$5 lz=$6 lt=$7
    local nodes
    nodes=$(num_nodes "$ngpu")
    local ntpn
    ntpn=$(ntasks_per_node "$ngpu")
    local partition
    partition=$(partition_for "$ngpu")
    local timelimit
    timelimit=$(time_limit_for "$ngpu")
    local label="${type}_N$(printf '%03d' "$ngpu")"
    local lattice_str="${lx}x${ly}x${lz}x${lt}"

    # Relative binary paths from the run dir (bench/runs/bench_*/), which is
    # 3 levels below applications/suN_gauge/.  Using relative paths keeps the
    # generated batch.sh portable across local and Roihu paths — the script
    # must still be *submitted* from Roihu (via ssh + sbatch), not locally.
    local BIN_VANILLA="../../../build_vanilla/suN_gauge_vanilla"
    local BIN_OVERLAP="../../../build_overlap/suN_gauge_overlap"
    local BIN_CCL="../../../build_ccl/suN_gauge_ccl"
    local BIN_CCL_OVL="../../../build_ccl_overlap/suN_gauge_ccl_overlap"
    local BIN_SHMEM="../../../build_shmem/suN_gauge_shmem"
    local BIN_SHMEM_OVL="../../../build_shmem_overlap/suN_gauge_shmem_overlap"

    cat > "${run_dir}/batch.sh" <<SLURM_EOF
#!/bin/bash -l
#SBATCH --job-name=suN_bench_${label}
#SBATCH --account=${ACCOUNT}
#SBATCH --partition=${partition}
#SBATCH --time=${timelimit}
#SBATCH --nodes=${nodes}
#SBATCH --ntasks-per-node=${ntpn}
#SBATCH --cpus-per-task=${CPUS_PER_TASK}
#SBATCH --gres=gpu:gh200:${ntpn}
#SBATCH --chdir=.
#SBATCH -o ./bench_output_%j.txt
#SBATCH -e ./bench_errors_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda nccl

# NVSHMEM lives inside nvhpc, no standalone module -- point at its libs directly.
export LD_LIBRARY_PATH="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem/lib:\$LD_LIBRARY_PATH"

HPCX_OMPI_DIR="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/hpcx/hpcx-2.25.1/ompi"

export OMP_NUM_THREADS=\${SLURM_CPUS_PER_TASK:-1}
export OMP_PLACES=cores
export OMP_PROC_BIND=spread

mkdir -p output

echo "=========================================================="
echo "suN_gauge scaling benchmark"
echo "type=${type}  ngpu=${ngpu}  lattice=${lattice_str}"
echo "Job \$SLURM_JOB_ID  \$(date)"
echo "BENCH_META: type=${type} ngpu=${ngpu} lattice=${lattice_str} traj=${BENCH_TRAJECTORIES} beta=${BENCH_BETA}"
echo "=========================================================="

# ── per-rank wrapper: assigns CUDA device, scopes HPCX MPI for shmem ─────────
make_wrap() {
    local binary=\$1 wrap=\$2 label=\$3
    local wrap_ld="\$LD_LIBRARY_PATH"
    local extra_env=""
    case "\$label" in
        *shmem*)
            wrap_ld="\$HPCX_OMPI_DIR/lib:\$LD_LIBRARY_PATH"
            extra_env="export OPAL_PREFIX=\"\$HPCX_OMPI_DIR\"
export NVSHMEM_SYMMETRIC_SIZE=2G"
            ;;
    esac
    cat > "\$wrap" <<WRAP_EOF
#!/bin/bash
export LD_LIBRARY_PATH="\$wrap_ld"
\$extra_env
export PATH="\$PATH"
export OMP_NUM_THREADS=${CPUS_PER_TASK}
export CUDA_VISIBLE_DEVICES=\\\$SLURM_LOCALID
exec \$binary
WRAP_EOF
    chmod +x "\$wrap"
}

# ── timer extraction from a HILA log file ────────────────────────────────────
# HILA timer lines: "Timer Name   :   total_s   count   avg_s   s   ..."
# Splitting on ':' and taking the first number in field 2 handles multi-word
# names ("MPI post receive", etc.) without needing per-name field offsets.
get_timer() {
    local file=\$1 pattern=\$2
    grep -m1 "^\${pattern}" "\$file" 2>/dev/null \
        | awk -F: 'NR==1{n=\$2+0; print (n==n)?n:"n/a"} END{if(NR==0) print "n/a"}'
}

# Per-trajectory avg from Measure_end timestamps.
# Measure_end lines: "Measure_end N time T" — successive T differences give
# per-trajectory wall time; we skip the first interval (cold-start warmup).
per_traj_avg() {
    local file=\$1
    awk '/^Measure_end /{
        t=\$NF+0
        if (prev>0 && n>0) { sum+=t-prev; cnt++ }
        prev=t; n++
    }
    END { if (cnt>0) printf "%.4f", sum/cnt; else print "n/a" }
    ' "\$file"
}

# ── run all 6 binaries sequentially ─────────────────────────────────────────
declare -A BINARIES
BINARIES=(
    [vanilla]="${BIN_VANILLA}"
    [overlap]="${BIN_OVERLAP}"
    [ccl]="${BIN_CCL}"
    [ccl_overlap]="${BIN_CCL_OVL}"
    [shmem]="${BIN_SHMEM}"
    [shmem_overlap]="${BIN_SHMEM_OVL}"
)
LABEL_ORDER=(vanilla overlap ccl ccl_overlap shmem shmem_overlap)

for lbl in "\${LABEL_ORDER[@]}"; do
    binary="\${BINARIES[\$lbl]}"
    outfile="output/\${lbl}.out"
    wrap="output/wrap_\${lbl}.sh"

    if [ ! -x "\$binary" ]; then
        echo ""
        echo "--- SKIP \$lbl: \$binary not found or not executable ---"
        echo "BENCH_RESULT: type=${type} ngpu=${ngpu} lattice=${lattice_str} label=\$lbl status=SKIP"
        continue
    fi

    make_wrap "\$binary" "\$wrap" "\$lbl"

    echo ""
    echo "--- \$lbl: \$(date) ---"

    # Fresh start every binary: prevent checkpoint resume from a previous run
    # in this same directory (run_status presence triggers resume logic in
    # libraries/tools/checkpoint.h regardless of which binary is running).
    rm -f run_status config

    timeout ${BINARY_TIMEOUT} srun --chdir="\$(pwd)" "\$wrap" > "\$outfile" 2>&1
    rc=\$?

    if [ \$rc -eq 124 ]; then
        echo "WARN: \$lbl killed by ${BINARY_TIMEOUT}s timeout"
    elif [ \$rc -ne 0 ]; then
        echo "WARN: \$lbl exited \$rc"
        tail -5 "\$outfile"
    else
        echo "OK: \$lbl finished cleanly"
    fi

    # Key headline metric
    upd_s=\$(get_timer "\$outfile" "Updates")
    pt_s=\$(per_traj_avg "\$outfile")
    hb_s=\$(get_timer "\$outfile" "Heatbath")
    stap_s=\$(get_timer "\$outfile" "Staplesum")
    mpi_post_s=\$(get_timer "\$outfile" "MPI post receive")
    mpi_wait_s=\$(get_timer "\$outfile" "MPI wait receive")
    mpi_send_s=\$(get_timer "\$outfile" "MPI send field")

    echo "BENCH_RESULT: type=${type} ngpu=${ngpu} lattice=${lattice_str} label=\$lbl updates_s=\$upd_s per_traj_s=\$pt_s rc=\$rc"
    echo "BENCH_TIMER:  type=${type} ngpu=${ngpu} label=\$lbl timer=Updates      total_s=\$upd_s"
    echo "BENCH_TIMER:  type=${type} ngpu=${ngpu} label=\$lbl timer=Heatbath     total_s=\$hb_s"
    echo "BENCH_TIMER:  type=${type} ngpu=${ngpu} label=\$lbl timer=Staplesum    total_s=\$stap_s"
    echo "BENCH_TIMER:  type=${type} ngpu=${ngpu} label=\$lbl timer=MPI_post_rcv total_s=\$mpi_post_s"
    echo "BENCH_TIMER:  type=${type} ngpu=${ngpu} label=\$lbl timer=MPI_wait_rcv total_s=\$mpi_wait_s"
    echo "BENCH_TIMER:  type=${type} ngpu=${ngpu} label=\$lbl timer=MPI_send     total_s=\$mpi_send_s"
done

echo ""
echo "=========================================================="
echo "Benchmark done: \$(date)"
echo "=========================================================="
SLURM_EOF

    chmod +x "${run_dir}/batch.sh"
}

# ──────────────────────────────────────────────────────────────────────────────
# Submit one scale point
# ──────────────────────────────────────────────────────────────────────────────

submit_one() {
    local ngpu=$1 type=$2 lx=$3 ly=$4 lz=$5 lt=$6
    local run_name="bench_${type}_N$(printf '%03d' "$ngpu")"
    local run_dir="${RUNS_DIR}/${run_name}"

    mkdir -p "${run_dir}"
    make_parameters "$lx" "$ly" "$lz" "$lt" > "${run_dir}/parameters"
    make_batch_script "${run_dir}" "$ngpu" "$type" "$lx" "$ly" "$lz" "$lt"

    echo "==> ${run_name}: ${lx}x${ly}x${lz}x${lt} on ${ngpu} GPUs ($(partition_for "$ngpu"), $(time_limit_for "$ngpu"))"

    if (( DRYRUN )); then
        echo "    [dryrun — not submitting]"
        echo "    run dir: ${run_dir}"
    else
        local jid
        jid=$(cd "${run_dir}" && sbatch batch.sh | awk '{print $NF}')
        echo "    submitted job ${jid}"
    fi
}

# ──────────────────────────────────────────────────────────────────────────────
# Strong and weak scaling loops
# ──────────────────────────────────────────────────────────────────────────────

run_strong() {
    local -a counts=("${STRONG_GPU_COUNTS[@]}")
    (( ${#CUSTOM_GPUS[@]} > 0 )) && counts=("${CUSTOM_GPUS[@]}")
    local lx=${STRONG_LATTICE[0]} ly=${STRONG_LATTICE[1]} lz=${STRONG_LATTICE[2]} lt=${STRONG_LATTICE[3]}
    echo "=== Strong scaling: fixed ${lx}x${ly}x${lz}x${lt} ==="
    for n in "${counts[@]}"; do
        submit_one "$n" "strong" "$lx" "$ly" "$lz" "$lt"
    done
}

run_weak() {
    local -a counts=("${WEAK_GPU_COUNTS[@]}")
    (( ${#CUSTOM_GPUS[@]} > 0 )) && counts=("${CUSTOM_GPUS[@]}")
    echo "=== Weak scaling: ${WEAK_BASE[*]} per GPU ==="
    for n in "${counts[@]}"; do
        local lattice_str
        lattice_str=$(weak_lattice "$n")
        read -r lx ly lz lt <<< "$lattice_str"
        submit_one "$n" "weak" "$lx" "$ly" "$lz" "$lt"
    done
}

# ──────────────────────────────────────────────────────────────────────────────

case "$SCALING_TYPE" in
    strong) run_strong ;;
    weak)   run_weak ;;
    both)   run_strong; echo ""; run_weak ;;
    *) echo "Unknown --type: $SCALING_TYPE  (choose strong|weak|both)"; exit 1 ;;
esac
