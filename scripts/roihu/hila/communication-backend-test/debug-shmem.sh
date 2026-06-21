#!/bin/bash -l
#SBATCH --job-name=debug_shmem_sun
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:14:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=4
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:4
#SBATCH -o ./slurm_output_debug_shmem_sun_%j.txt
#SBATCH -e ./slurm_errors_debug_shmem_sun_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
NVSHMEM_LIB="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem/lib"
HPCX_OMPI_DIR="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/hpcx/hpcx-2.25.1/ompi"
ulimit -c unlimited

# THOROUGH CONFIRMATION of the two fixes (start_gather guard + nvshmem_malloc
# gpuDeviceSynchronize guard), CLEAN binary (no trace). cold-start was 5/5 then
# 1/10 hang before; expect all-OK now. Plus real 18GB tiled-checkpoint restore.
REAL_CONFIG="$(pwd)/config"
base_ld_library_path="$HPCX_OMPI_DIR/lib:$NVSHMEM_LIB:$LD_LIBRARY_PATH"

run() {
    local tag=$1 bin=$2 mode=$3 reps=$4
    local d="$(pwd)/debug_conf_${SLURM_JOB_ID}_${tag}"
    mkdir -p "$d"
    if [ "$mode" = restore ]; then
        cfg="$REAL_CONFIG"
        printf 'trajectories 2\ntrajectory   0\nseed         959505175129757952\ntime         0\n' > "$d/run_status"
    else
        cfg="cold_nonexistent_$tag"; rm -f "$d/run_status"
    fi
    cat > "$d/parameters" <<PARAM
lattice size                   100,100,100,32
beta                           8
delta beta fraction            0
overrelax steps                4
updates in trajectory          1
trajectories                   2
thermalization                 0
random seed                    12345
traj/saved                     1000
config name                    $cfg
PARAM
    local wrap="$d/wrap.sh"
    cat > "$wrap" <<EOF
#!/bin/bash
ulimit -c unlimited
export LD_LIBRARY_PATH="$base_ld_library_path"
export OPAL_PREFIX="$HPCX_OMPI_DIR"
export PATH="$PATH"
export OMP_NUM_THREADS="$OMP_NUM_THREADS"
export NVSHMEM_SYMMETRIC_SIZE=2G
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
exec "$bin"
EOF
    chmod +x "$wrap"
    local ok=0 hang=0 err=0
    for rep in $(seq 1 $reps); do
        timeout 60 srun --chdir="$d" "$wrap" > "$d/out_${rep}.txt" 2>&1
        local rc=$?
        if [ $rc -eq 124 ]; then hang=$((hang+1))
        elif grep -qa "^MEAS" "$d/out_${rep}.txt"; then ok=$((ok+1))
        else err=$((err+1)); fi
    done
    echo ">>> $tag ($mode): OK=$ok HANG=$hang ERR=$err of $reps"
}

echo "=== thorough fix confirmation: job $SLURM_JOB_ID ==="
run shmem_cold        "$(pwd)/build_shmem/suN_gauge_shmem"                  cold    10
run shmemovl_cold     "$(pwd)/build_shmem_overlap/suN_gauge_shmem_overlap" cold    5
run shmem_restore     "$(pwd)/build_shmem/suN_gauge_shmem"                  restore 2
run shmemovl_restore  "$(pwd)/build_shmem_overlap/suN_gauge_shmem_overlap" restore 2
