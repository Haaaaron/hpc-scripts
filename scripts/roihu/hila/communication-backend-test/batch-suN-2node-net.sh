#!/bin/bash -l
#SBATCH --job-name=suN_2node
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:15:00
#SBATCH --nodes=2
#SBATCH --ntasks-per-node=4
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:4
#SBATCH -o ./slurm_output_2node_%j.txt
#SBATCH -e ./slurm_errors_2node_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda nccl
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
NVSHMEM_LIB="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem/lib"
HPCX_OMPI_DIR="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/hpcx/hpcx-2.25.1/ompi"
REAL_CONFIG="$(pwd)/config"

# 2-NODE (8 GH200) NETWORK TEST: exercises inter-node comm over IB for every
# backend. cold-start = inter-node neighbour gathers in staplesum; restore =
# inter-node config_read scatter. All committed fixes included.
run() {
    local label=$1 bin=$2 mode=$3
    local d="$(pwd)/net_${SLURM_JOB_ID}_${label}_${mode}"
    mkdir -p "$d"
    local extra="" ld="$LD_LIBRARY_PATH"
    case "$label" in
        *shmem*) ld="$HPCX_OMPI_DIR/lib:$NVSHMEM_LIB:$LD_LIBRARY_PATH"
                 extra="export OPAL_PREFIX=\"$HPCX_OMPI_DIR\"
export NVSHMEM_SYMMETRIC_SIZE=2G" ;;
    esac
    if [ "$mode" = restore ]; then
        cfg="$REAL_CONFIG"
        printf 'trajectories 3\ntrajectory   0\nseed         959505175129757952\ntime         0\n' > "$d/run_status"
    else
        cfg="cold_nonexistent"; rm -f "$d/run_status"
    fi
    cat > "$d/parameters" <<PARAM
lattice size                   100,100,100,32
beta                           8
delta beta fraction            0
overrelax steps                4
updates in trajectory          1
trajectories                   3
thermalization                 0
random seed                    12345
traj/saved                     1000
config name                    $cfg
PARAM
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
    timeout 120 srun --chdir="$d" "$wrap" > "$d/out.txt" 2>&1
    local rc=$?
    grep '^MEAS' "$d/out.txt" > "$d/meas.txt" 2>/dev/null
    local nm=$(wc -l < "$d/meas.txt")
    if [ $rc -eq 124 ]; then echo ">>> $label/$mode: HANG (124)"
    elif [ "$nm" -gt 0 ]; then echo ">>> $label/$mode: OK exit=$rc, $nm MEAS lines"
    else echo ">>> $label/$mode: FAIL exit=$rc, no MEAS"; tail -5 "$d/out.txt"; fi
}

echo "=== 2-node (8 GH200) network test: job $SLURM_JOB_ID  nodes=$SLURM_NNODES ==="
srun -l hostname | sort | sed 's/^/node: /'
echo "--- cold-start (inter-node neighbour gathers) ---"
run vanilla       "$(pwd)/build_vanilla/suN_gauge_vanilla"               cold
run overlap       "$(pwd)/build_overlap/suN_gauge_overlap"               cold
run ccl           "$(pwd)/build_ccl/suN_gauge_ccl"                       cold
run ccl_overlap   "$(pwd)/build_ccl_overlap/suN_gauge_ccl_overlap"       cold
run shmem         "$(pwd)/build_shmem/suN_gauge_shmem"                   cold
run shmem_overlap "$(pwd)/build_shmem_overlap/suN_gauge_shmem_overlap"   cold
echo "--- restore (inter-node config_read scatter) ---"
run ccl           "$(pwd)/build_ccl/suN_gauge_ccl"                       restore
run shmem         "$(pwd)/build_shmem/suN_gauge_shmem"                   restore

echo ""
echo "=== overlap-trio bit-identity (cold) ==="
d="net_${SLURM_JOB_ID}"
if diff -q "${d}_overlap_cold/meas.txt" "${d}_ccl_overlap_cold/meas.txt" >/dev/null 2>&1 && \
   diff -q "${d}_overlap_cold/meas.txt" "${d}_shmem_overlap_cold/meas.txt" >/dev/null 2>&1; then
    echo "overlap == ccl_overlap == shmem_overlap : BIT-IDENTICAL"
else
    echo "overlap trio differs (showing first MEAS of each):"
    for v in overlap ccl_overlap shmem_overlap; do echo -n "$v: "; head -1 "${d}_${v}_cold/meas.txt" 2>/dev/null; done
fi
echo "=== vanilla vs overlap first MEAS (sanity, within-MC expected) ==="
head -1 "${d}_vanilla_cold/meas.txt" 2>/dev/null
head -1 "${d}_overlap_cold/meas.txt" 2>/dev/null
