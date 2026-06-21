#!/bin/bash -l
#SBATCH --job-name=CCRCB_test
#SBATCH --account=<project>
#SBATCH --partition=gpularge
#SBATCH --time=00:15:00
#SBATCH --nodes=4
#SBATCH --ntasks-per-node=4
#SBATCH --cpus-per-task=72  # The product should be 72 if requesting 1 GPU per node
#SBATCH --gres=gpu:gh200:4  # Corresponds to 1 GPU per node
#SBATCH -o ./slurm_output/bench_%j.txt
#SBATCH -e ./slurm_errors/bench_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
# Set the number of CPU threads based on cpus-per-task

module load nvhpc/26.3
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}

# Place and bind CPU threads to single CPU cores
# Comment the following lines if binding is not desired
export OMP_PLACES=cores
export OMP_PROC_BIND=spread
export CUDA_VISIBLE_DEVICES=$SLURM_LOCALID

# --- 1. SYSTEM CONFIGURATION ---
export NVHPC_ROOT=/global/exafs/groups/gh/spack-1.0.2-20251008/opt/linux-neoverse_v2/nvhpc-25.9-wzo57cr7ncwj6refsynd5b4bkjtz34dt/Linux_aarch64/25.9
export NCCL_HOME=$NVHPC_ROOT/comm_libs/nccl
export NVSHMEM_HOME=$NVHPC_ROOT/comm_libs/nvshmem
export LD_LIBRARY_PATH=$NCCL_HOME/lib:$NVSHMEM_HOME/lib:$NVHPC_ROOT/cuda/13.0/lib64:$LD_LIBRARY_PATH

# --- 2. COMMUNICATION TUNING ---
export NCCL_NET_GDR_LEVEL=3
export NCCL_DMABUF_ENABLE=1
export NCCL_CROSS_NIC='1'
export NCCL_NET_GDR_LEVEL="PHB"
export NCCL_PROTO="simple"
export NVSHMEM_SYMMETRIC_SIZE=16G
export NVSHMEM_BOOTSTRAP=mpi
export OMPI_MCA_opal_cuda_support=1
export NVSHMEM_REMOTE_TRANSPORT=ibrc
#export UCX_RNDV_SCHEME=put_zcopy
#export UCX_RNDV_THRESH=inf
#export UCX_RNDV_FRAG_SIZE=8m         # --- 3. EXECUTION SETUP ---
export UCX_NET_DEVICES=mlx5_0:1
export UCX_IB_GPU_DIRECT_RDMA=yes
export NCCL_GDR_COPY_FLUSH_DISABLE=1  # Optimization for Hopper
export NCCL_NET_GDR_LEVEL=3
NUM_TASKS=$SLURM_NTASKS
SUBMIT_DIR=${SLURM_SUBMIT_DIR:-$PWD}
mkdir -p slurm_output slurm_errors
export TMPDIR=/tmp

MODE=${1:-1}
BINARY="${SUBMIT_DIR}/build/benchmark"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")

# --- Set of run files executed for every mode submission ---
# Edit this list to control which studies are benchmarked.
RUN_FILES=(
    "${SUBMIT_DIR}/runs/runs_msgsize.txt"
    "${SUBMIT_DIR}/runs/runs_bandwidth.txt"
    "${SUBMIT_DIR}/runs/runs_volume.txt"
)

echo "Executing Benchmark on $NUM_TASKS ranks"
echo "Mode: $MODE"
echo "Run files: ${RUN_FILES[*]}"

for CONFIG in "${RUN_FILES[@]}"; do
    CONFIG_BASE=$(basename "$CONFIG" .txt)
    if [ "$CONFIG_BASE" = "runs" ]; then
        STUDY="timing"
    else
        STUDY="${CONFIG_BASE#runs_}"
    fi

    echo ""
    echo "=== Study: $STUDY | Config: $CONFIG ==="

case $MODE in
  1)
    RESULTS_DIR="${SUBMIT_DIR}/results_${STUDY}_${NUM_TASKS}_ranks_${TIMESTAMP}"
    mkdir -p "$RESULTS_DIR"
    srun \
        bash -c 'if [ "${OMPI_COMM_WORLD_RANK:-0}" -eq 0 ]; then "$0" "$@" 2>&1 | tee -a '"$RESULTS_DIR"'/output_rank${OMPI_COMM_WORLD_RANK:-0}.txt; else "$0" "$@" >> '"$RESULTS_DIR"'/output_rank${OMPI_COMM_WORLD_RANK:-0}.txt 2>&1; fi' \
        $BINARY $CONFIG $RESULTS_DIR
    ;;

  2|profile_ncu)
    RESULTS_DIR="${SUBMIT_DIR}/results_ncu_${STUDY}_${NUM_TASKS}_ranks_${TIMESTAMP}"
    NCU_DIR="$RESULTS_DIR/ncu"
    mkdir -p "$NCU_DIR"

    export CCRCB_PROFILING_ONLY=1
    cp "$CONFIG" "$RESULTS_DIR/run_config.txt"

    echo "Running Nsight Compute (Targeting Rank 0)..." | tee -a "$RESULTS_DIR/output.txt"
    chmod +x ${SUBMIT_DIR}/profile_ncu.sh
    export CCRCB_NCU_PASS=1
    export NCU_OUT_DIR="$NCU_DIR"

    srun \
        -x CCRCB_PROFILING_ONLY -x CCRCB_NCU_PASS -x NCU_OUT_DIR \
        "${SUBMIT_DIR}/profile_ncu.sh" "$BINARY" "$CONFIG" "$RESULTS_DIR" 2>&1 | tee -a "$RESULTS_DIR/output.txt"
    wait
    unset CCRCB_NCU_PASS

    echo "Exporting NCU reports..." | tee -a "$RESULTS_DIR/output.txt"
    if [ -f "${NCU_DIR}/ncu_metrics_rank0.ncu-rep" ]; then
        ncu --import "${NCU_DIR}/ncu_metrics_rank0.ncu-rep" --csv --page=raw > "${NCU_DIR}/ncu_metrics_rank0.csv" 2>/dev/null
        echo "  -> Rank 0 NCU metrics produced." | tee -a "$RESULTS_DIR/output.txt"
    else
        echo "  -> ERROR: ncu_metrics_rank0.ncu-rep not found in $NCU_DIR" | tee -a "$RESULTS_DIR/output.txt"
    fi
    ;;

  3|profile_nsys)
    RESULTS_DIR="${SUBMIT_DIR}/results_metrics_${STUDY}_${NUM_TASKS}_ranks_${TIMESTAMP}"
    NSYS_DIR="$RESULTS_DIR/nsys"
    mkdir -p "$NSYS_DIR"

    export CCRCB_PROFILING_ONLY=1
    cp "$CONFIG" "$RESULTS_DIR/run_config.txt"

    echo "Running Nsight Systems (Full Timeline)..." | tee -a "$RESULTS_DIR/output.txt"
    chmod +x ${SUBMIT_DIR}/profile_nsys.sh
    export CCRCB_NSYS_PASS=1
    export NSYS_OUT_DIR="$NSYS_DIR"

    srun \
        -x CCRCB_PROFILING_ONLY -x CCRCB_NSYS_PASS -x NSYS_OUT_DIR \
        "${SUBMIT_DIR}/profile_nsys.sh" "$BINARY" "$CONFIG" "$RESULTS_DIR" 2>&1 | tee -a "$RESULTS_DIR/output.txt"
    wait
    unset CCRCB_NSYS_PASS

    echo "Waiting for NSYS files to flush..." | tee -a "$RESULTS_DIR/output.txt"
    sleep 5

    echo "Exporting NSYS timelines to SQLite..." | tee -a "$RESULTS_DIR/output.txt"

    STATS_DIR="${NSYS_DIR}/stats"
    mkdir -p "$STATS_DIR"

    if [ -f "${NSYS_DIR}/nsys_rank0.nsys-rep" ]; then
        echo "  -> Exporting nsys_rank0.nsys-rep to SQLite..." | tee -a "$RESULTS_DIR/output.txt"
        nsys export --type=sqlite "${NSYS_DIR}/nsys_rank0.nsys-rep" --output "${NSYS_DIR}/nsys_rank0.sqlite" --force-overwrite true >/dev/null 2>&1
        mv "${NSYS_DIR}/nsys_rank0.nsys-rep" "$STATS_DIR/"
    else
        echo "  -> ERROR: nsys_rank0.nsys-rep not found in $NSYS_DIR" | tee -a "$RESULTS_DIR/output.txt"
    fi

    SQLITE_BASE="${NSYS_DIR}/nsys_rank0.sqlite"
    if [ -f "$SQLITE_BASE" ]; then
        NUM_RUNS=$(grep -v '^#' "$CONFIG" | grep '(' | wc -l)
        BACKENDS=($(grep -v '^#' "$CONFIG" | grep '(' | awk '{print $NF}'))
        echo "Generating NSYS CSV Stats..." | tee -a "$RESULTS_DIR/output.txt"
        for i in $(seq 0 $((NUM_RUNS-1))); do
            TAG="${BACKENDS[$i]}_Run$i"
            nsys stats --report nvtx_sum --format csv --filter-nvtx="Profiling_Overlapped_$TAG" \
                --output "$STATS_DIR/nsys_nvtx_run$i" "$SQLITE_BASE" >/dev/null 2>&1
        done
    fi
    ;;
esac
done  # end RUN_FILES loop

echo "Run Complete."
