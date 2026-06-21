#!/usr/bin/env bash
# Env-var tuning sweep submission driver for suN_gauge on Roihu.
#
# Runs a one-factor-at-a-time (OFAT) Phase 1 sweep over curated UCX / NCCL /
# NVSHMEM environment variables, one Slurm job per transport backend.  All
# experiments for a backend run sequentially in that single job.
#
# Usage:
#   bash bench/submit_tune.sh [--backend mpi|nccl|shmem] [--ngpu N] [--traj N] [--dryrun]
#   bash bench/submit_tune.sh --backend nccl --combine ALGO_Ring GDR_L3 [--ngpu N]
#
# --backend can be given multiple times or comma-separated (default: all three).
# --combine triggers a Phase 2 job that tests EXP1, EXP2, EXP1+EXP2, baseline.
#
# Output layout:
#   bench/tune/tune_{backend}_N{NNN}/
#       parameters            -- HILA parameters file
#       batch.sh              -- Slurm job (auto-submitted)
#       tune_output_*.txt     -- Slurm stdout (after job runs)
#       output/               -- per-experiment raw HILA logs
#
# Results are aggregated by parse_tune.py.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TUNE_DIR="$SCRIPT_DIR/tune"

# ──────────────────────────────────────────────────────────────────────────────
# Tunable constants
# ──────────────────────────────────────────────────────────────────────────────

ACCOUNT="<project>"
GPUS_PER_NODE=4
CPUS_PER_TASK=72

# Fixed lattice for all tuning runs (strong-scaling 128³×64).
TUNE_LATTICE=(128 128 128 64)

# Default experiment settings.
TUNE_TRAJECTORIES=20        # fewer than bench (50) so the job fits in gputest
TUNE_THERMALIZATION=0
TUNE_TRAJ_SAVED=1000000
TUNE_BETA=8
TUNE_SEED=42

# Per-experiment timeout: 20 traj × ~1 s/traj + 30 s overhead is well under 300 s.
BINARY_TIMEOUT=300

# ──────────────────────────────────────────────────────────────────────────────
# Experiment definitions
# Format: "NAME|VAR1=VAL1 VAR2=VAL2 ..."   (empty vars string → baseline)
# ──────────────────────────────────────────────────────────────────────────────

MPI_EXPERIMENTS=(
    "baseline|"
    "UCX_TLS_rc|UCX_TLS=rc,sm,self"
    "UCX_TLS_rc_cuipc|UCX_TLS=rc:cuda_ipc,sm,self"
    "UCX_NET_DEV|UCX_NET_DEVICES=mlx5_0:1"
    "UCX_RNDV_0|UCX_RNDV_THRESH=0"
    "UCX_RNDV_inf|UCX_RNDV_THRESH=inf"
    "UCX_RNDV_4k|UCX_RNDV_THRESH=4096"
    "UCX_GDRDMA|UCX_IB_GPU_DIRECT_RDMA=yes"
    "UCX_EAGER2|UCX_MAX_EAGER_RAILS=2"
    "CUDA_MAXCONN|CUDA_DEVICE_MAX_CONNECTIONS=32"
    "HCOLL|OMPI_MCA_coll_hcoll_enable=1"
)

NCCL_EXPERIMENTS=(
    "baseline|"
    "ALGO_Ring|NCCL_ALGO=Ring"
    "ALGO_Tree|NCCL_ALGO=Tree"
    "PROTO_LL|NCCL_PROTO=LL"
    "PROTO_LL128|NCCL_PROTO=LL128"
    "PROTO_Simple|NCCL_PROTO=Simple"
    "GDR_L3|NCCL_NET_GDR_LEVEL=3"
    "GDR_READ|NCCL_NET_GDR_READ=1"
    "DMABUF|NCCL_DMABUF_ENABLE=1"
    "CROSS_NIC|NCCL_CROSS_NIC=1"
    "CH4|NCCL_MIN_NCHANNELS=4"
    "CH8|NCCL_MIN_NCHANNELS=8"
    "FLUSH_DIS|NCCL_GDR_COPY_FLUSH_DISABLE=1"
    "CCRCB_SET|NCCL_NET_GDR_LEVEL=3 NCCL_DMABUF_ENABLE=1 NCCL_CROSS_NIC=1 NCCL_PROTO=Simple NCCL_GDR_COPY_FLUSH_DISABLE=1"
)

NVSHMEM_EXPERIMENTS=(
    "baseline|"
    "IBRC|NVSHMEM_REMOTE_TRANSPORT=ibrc"
    "NO_VMM|NVSHMEM_DISABLE_CUDA_VMM=1"
    "SYM_1G|NVSHMEM_SYMMETRIC_SIZE=1G"
    "SYM_4G|NVSHMEM_SYMMETRIC_SIZE=4G"
    "UCX_TLS_rc|UCX_TLS=rc,sm,self"
    "UCX_GDRDMA|UCX_IB_GPU_DIRECT_RDMA=yes"
    "UCX_NET_DEV|UCX_NET_DEVICES=mlx5_0:1"
    "CCRCB_SET|NVSHMEM_REMOTE_TRANSPORT=ibrc UCX_NET_DEVICES=mlx5_0:1 UCX_IB_GPU_DIRECT_RDMA=yes"
)

# ──────────────────────────────────────────────────────────────────────────────
# Argument parsing
# ──────────────────────────────────────────────────────────────────────────────

declare -a BACKENDS=()
NGPU=8
TRAJ=$TUNE_TRAJECTORIES
DRYRUN=0
declare -a COMBINE=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --backend)
            IFS=',' read -ra _b <<< "$2"
            BACKENDS+=("${_b[@]}")
            shift 2 ;;
        --ngpu)   NGPU="$2";   shift 2 ;;
        --traj)   TRAJ="$2";   shift 2 ;;
        --combine)
            COMBINE=("$2" "$3")
            shift 3 ;;
        --dryrun) DRYRUN=1; shift ;;
        -h|--help)
            sed -n '2,16p' "${BASH_SOURCE[0]}"
            exit 0 ;;
        *) echo "Unknown argument: $1"; exit 1 ;;
    esac
done

[[ ${#BACKENDS[@]} -eq 0 ]] && BACKENDS=(mpi nccl shmem)

# ──────────────────────────────────────────────────────────────────────────────
# Helpers
# ──────────────────────────────────────────────────────────────────────────────

# Backend → primary binary label and relative path from tune run dir
# (tune/tune_<backend>_N<NNN>/ → ../../../../build_* would be 4 levels, but
#  tune/ is inside bench/ which is inside suN_gauge/, so:
#  tune_dir/  ← bench/tune/tune_backend_N008/
#  ../../     ← bench/tune/  → bench/
#  ../../../  ← bench/
#  ../../../../ ← suN_gauge/... wait:
#
#  suN_gauge/bench/tune/tune_nccl_N008/
#  ../       = bench/tune/
#  ../../    = bench/
#  ../../../  = suN_gauge/
#
#  So binary is at ../../../build_<variant>/suN_gauge_<variant>  (same depth as bench/runs/)

backend_label() {
    case "$1" in
        mpi)   echo "vanilla" ;;
        nccl)  echo "ccl" ;;
        shmem) echo "shmem" ;;
        *) echo "ERROR: unknown backend $1" >&2; exit 1 ;;
    esac
}

backend_binary() {
    local lbl
    lbl=$(backend_label "$1")
    echo "../../../build_${lbl}/suN_gauge_${lbl}"
}

num_nodes()       { echo $(( ($1 + GPUS_PER_NODE - 1) / GPUS_PER_NODE )); }
ntasks_per_node() { (( $1 < GPUS_PER_NODE )) && echo "$1" || echo "$GPUS_PER_NODE"; }
partition_for()   { (( $1 <= 8 )) && echo "gputest" || echo "gpumedium"; }
time_limit_for()  { (( $1 <= 8 )) && echo "00:15:00" || echo "01:00:00"; }

# Look up the vars string for an experiment name from the appropriate array.
get_vars_for_exp() {
    local target="$1" backend="$2"
    local arr_name
    case "$backend" in
        mpi)   arr_name="MPI_EXPERIMENTS[@]" ;;
        nccl)  arr_name="NCCL_EXPERIMENTS[@]" ;;
        shmem) arr_name="NVSHMEM_EXPERIMENTS[@]" ;;
        *) echo "ERROR: unknown backend '$backend'" >&2; return 1 ;;
    esac
    for entry in "${!arr_name}"; do
        if [[ "${entry%%|*}" == "$target" ]]; then
            echo "${entry#*|}"
            return 0
        fi
    done
    echo "ERROR: experiment '$target' not found in ${backend} experiments" >&2
    return 1
}

# ──────────────────────────────────────────────────────────────────────────────
# Parameters file
# ──────────────────────────────────────────────────────────────────────────────

make_parameters() {
    local lx=$1 ly=$2 lz=$3 lt=$4 traj=$5
    cat <<EOF
lattice size                   ${lx},${ly},${lz},${lt}
beta                           ${TUNE_BETA}
delta beta fraction            0
overrelax steps                4
updates in trajectory          1
trajectories                   ${traj}
thermalization                 ${TUNE_THERMALIZATION}
random seed                    ${TUNE_SEED}
traj/saved                     ${TUNE_TRAJ_SAVED}
config name                    config
EOF
}

# ──────────────────────────────────────────────────────────────────────────────
# Batch script
# ──────────────────────────────────────────────────────────────────────────────
# Variables expanded at generation time (no backslash): $backend, $ngpu, etc.
# Variables escaped with \$: survive until the job runs on the cluster.
# Variables escaped with \\\$: survive into the per-rank wrapper script.

make_tune_batch_script() {
    local run_dir=$1 backend=$2 ngpu=$3 traj=$4
    shift 4
    local -a experiments=("$@")

    local nodes ntpn partition timelimit
    nodes=$(num_nodes "$ngpu")
    ntpn=$(ntasks_per_node "$ngpu")
    partition=$(partition_for "$ngpu")
    timelimit=$(time_limit_for "$ngpu")

    local lbl
    lbl=$(backend_label "$backend")
    local binary
    binary=$(backend_binary "$backend")

    local lx=${TUNE_LATTICE[0]} ly=${TUNE_LATTICE[1]} lz=${TUNE_LATTICE[2]} lt=${TUNE_LATTICE[3]}
    local lattice_str="${lx}x${ly}x${lz}x${lt}"
    local run_label
    run_label="$(basename "$run_dir")"
    local exp_count=${#experiments[@]}

    cat > "${run_dir}/batch.sh" <<SLURM_EOF
#!/bin/bash -l
#SBATCH --job-name=suN_tune_${run_label}
#SBATCH --account=${ACCOUNT}
#SBATCH --partition=${partition}
#SBATCH --time=${timelimit}
#SBATCH --nodes=${nodes}
#SBATCH --ntasks-per-node=${ntpn}
#SBATCH --cpus-per-task=${CPUS_PER_TASK}
#SBATCH --gres=gpu:gh200:${ntpn}
#SBATCH --chdir=.
#SBATCH -o ./tune_output_%j.txt
#SBATCH -e ./tune_errors_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda nccl

# NVSHMEM lives inside nvhpc, no standalone module.
export LD_LIBRARY_PATH="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem/lib:\$LD_LIBRARY_PATH"

HPCX_OMPI_DIR="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/hpcx/hpcx-2.25.1/ompi"

export OMP_NUM_THREADS=\${SLURM_CPUS_PER_TASK:-1}
export OMP_PLACES=cores
export OMP_PROC_BIND=spread

mkdir -p output

echo "=========================================================="
echo "suN_gauge env-var tuning sweep"
echo "backend=${backend}  label=${lbl}  ngpu=${ngpu}  lattice=${lattice_str}"
echo "Job \$SLURM_JOB_ID  \$(date)"
echo "TUNE_META: backend=${backend} ngpu=${ngpu} lattice=${lattice_str} traj=${traj} exp_count=${exp_count}"
echo "=========================================================="

# ── per-rank wrapper: assigns CUDA device, scopes HPCX MPI for shmem ─────────
# 4th arg (extra_vars) is a space-separated list of VAR=VAL tuning overrides;
# each becomes an "export VAR=VAL" line AFTER the standard shmem env block so
# that tuning overrides (e.g. NVSHMEM_SYMMETRIC_SIZE=1G) win over the default.
make_wrap() {
    local binary=\$1 wrap=\$2 label=\$3 extra_vars="\${4:-}"
    local wrap_ld="\$LD_LIBRARY_PATH"
    local extra_env=""
    case "\$label" in
        *shmem*)
            wrap_ld="\$HPCX_OMPI_DIR/lib:\$LD_LIBRARY_PATH"
            extra_env="export OPAL_PREFIX=\"\$HPCX_OMPI_DIR\"
export NVSHMEM_SYMMETRIC_SIZE=2G"
            ;;
    esac
    {
        echo '#!/bin/bash'
        echo "export LD_LIBRARY_PATH=\"\$wrap_ld\""
        [ -n "\$extra_env" ] && printf '%s\n' "\$extra_env"
        for kv in \$extra_vars; do echo "export \$kv"; done
        echo "export PATH=\"\$PATH\""
        echo "export OMP_NUM_THREADS=${CPUS_PER_TASK}"
        echo 'export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID'
        echo "exec \$binary"
    } > "\$wrap"
    chmod +x "\$wrap"
}

# ── timer extraction ──────────────────────────────────────────────────────────
get_timer() {
    local file=\$1 pattern=\$2
    grep -m1 "^\${pattern}" "\$file" 2>/dev/null \
        | awk -F: 'NR==1{n=\$2+0; print (n==n)?n:"n/a"} END{if(NR==0) print "n/a"}'
}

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

# ── binary under test ─────────────────────────────────────────────────────────
BINARY="${binary}"
LABEL="${lbl}"

if [ ! -x "\$BINARY" ]; then
    echo "FATAL: binary not found or not executable: \$BINARY"
    exit 1
fi

# ── experiment list ───────────────────────────────────────────────────────────
EXPERIMENTS=(
$(for e in "${experiments[@]}"; do printf '    "%s"\n' "$e"; done)
)

# ── sweep ─────────────────────────────────────────────────────────────────────
for entry in "\${EXPERIMENTS[@]}"; do
    name="\${entry%%|*}"
    vars="\${entry#*|}"
    outfile="output/\${name}.out"
    wrap="output/wrap_\${name}.sh"

    make_wrap "\$BINARY" "\$wrap" "\$LABEL" "\$vars"

    echo ""
    echo "--- exp=\$name label=${lbl} \$(date) ---"
    [ -n "\$vars" ] && echo "    vars: \$vars"

    rm -f run_status config

    timeout ${BINARY_TIMEOUT} srun --chdir="\$(pwd)" "\$wrap" > "\$outfile" 2>&1
    rc=\$?

    if [ \$rc -eq 124 ]; then
        echo "WARN: \$name killed by ${BINARY_TIMEOUT}s timeout"
    elif [ \$rc -ne 0 ]; then
        echo "WARN: \$name exited \$rc"
        tail -5 "\$outfile"
    else
        echo "OK: \$name finished cleanly"
    fi

    pt_s=\$(per_traj_avg "\$outfile")
    upd_s=\$(get_timer "\$outfile" "Updates")
    stap_s=\$(get_timer "\$outfile" "Staplesum")
    mpi_wait_s=\$(get_timer "\$outfile" "MPI wait receive")
    mpi_post_s=\$(get_timer "\$outfile" "MPI post receive")

    echo "TUNE_RESULT: backend=${backend} ngpu=${ngpu} lattice=${lattice_str} exp=\$name label=${lbl} per_traj_s=\$pt_s rc=\$rc"
    echo "TUNE_TIMER:  backend=${backend} ngpu=${ngpu} exp=\$name timer=Updates      total_s=\$upd_s"
    echo "TUNE_TIMER:  backend=${backend} ngpu=${ngpu} exp=\$name timer=Staplesum    total_s=\$stap_s"
    echo "TUNE_TIMER:  backend=${backend} ngpu=${ngpu} exp=\$name timer=MPI_wait_rcv total_s=\$mpi_wait_s"
    echo "TUNE_TIMER:  backend=${backend} ngpu=${ngpu} exp=\$name timer=MPI_post_rcv total_s=\$mpi_post_s"
done

echo ""
echo "=========================================================="
echo "Tuning done: \$(date)"
echo "=========================================================="
SLURM_EOF

    chmod +x "${run_dir}/batch.sh"
}

# ──────────────────────────────────────────────────────────────────────────────
# Submit one tuning job
# ──────────────────────────────────────────────────────────────────────────────

submit_one() {
    local backend=$1 ngpu=$2 traj=$3 run_dir=$4
    shift 4
    local -a experiments=("$@")

    local lx=${TUNE_LATTICE[0]} ly=${TUNE_LATTICE[1]} lz=${TUNE_LATTICE[2]} lt=${TUNE_LATTICE[3]}

    mkdir -p "${run_dir}"
    make_parameters "$lx" "$ly" "$lz" "$lt" "$traj" > "${run_dir}/parameters"
    make_tune_batch_script "${run_dir}" "$backend" "$ngpu" "$traj" "${experiments[@]}"

    local n_exp=${#experiments[@]}
    echo "==> $(basename "$run_dir"): backend=$backend, ${n_exp} experiments, ${ngpu} GPUs ($(partition_for "$ngpu"), $(time_limit_for "$ngpu"))"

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
# Main
# ──────────────────────────────────────────────────────────────────────────────

if [[ ${#COMBINE[@]} -gt 0 ]]; then
    # Phase 2: test the best two individual winners and their combination.
    if [[ ${#BACKENDS[@]} -ne 1 ]]; then
        echo "Error: --combine requires exactly one --backend"; exit 1
    fi
    backend="${BACKENDS[0]}"
    exp1="${COMBINE[0]}"
    exp2="${COMBINE[1]}"

    vars1=$(get_vars_for_exp "$exp1" "$backend")
    vars2=$(get_vars_for_exp "$exp2" "$backend")
    combined="${vars1} ${vars2}"

    declare -a PHASE2_EXPERIMENTS=(
        "baseline|"
        "${exp1}|${vars1}"
        "${exp2}|${vars2}"
        "${exp1}_${exp2}|${combined}"
    )

    run_dir="${TUNE_DIR}/tune_${backend}_N$(printf '%03d' "$NGPU")_phase2"
    submit_one "$backend" "$NGPU" "$TRAJ" "$run_dir" "${PHASE2_EXPERIMENTS[@]}"
else
    # Phase 1: full OFAT sweep per backend.
    mkdir -p "$TUNE_DIR"
    for backend in "${BACKENDS[@]}"; do
        declare -a experiments=()
        case "$backend" in
            mpi)   experiments=("${MPI_EXPERIMENTS[@]}") ;;
            nccl)  experiments=("${NCCL_EXPERIMENTS[@]}") ;;
            shmem) experiments=("${NVSHMEM_EXPERIMENTS[@]}") ;;
            *) echo "Unknown backend: $backend"; exit 1 ;;
        esac
        run_dir="${TUNE_DIR}/tune_${backend}_N$(printf '%03d' "$NGPU")"
        submit_one "$backend" "$NGPU" "$TRAJ" "$run_dir" "${experiments[@]}"
    done
fi
