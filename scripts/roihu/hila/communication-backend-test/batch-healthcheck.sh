#!/bin/bash -l
#SBATCH --job-name=healthcheck
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:15:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=2
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:2
#SBATCH -o ./slurm_output_%j.txt
#SBATCH -e ./slurm_errors_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
# See applications/suN_gauge/batch_roihu_test.sh for why this is needed (Lmod
# MODULEPATH setup skips itself for non-interactive shells otherwise).
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

# Do NOT module purge -- see batch_roihu_test.sh for why.
module load openmpi cuda nccl

# Without this, OpenMP defaults to one thread per --cpus-per-task (72) per
# rank -- severe oversubscription, esp. alongside other concurrent jobs on
# the same account/node. batch_roihu_test.sh already sets this; this script
# didn't, and a run without it appeared to hang for the full 15min limit
# with zero output (confirmed 2026-06-20: the same binary, same lattice,
# completed in ~1s once this was set in a standalone debug run).
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
export OMP_PLACES=cores
export OMP_PROC_BIND=spread

# NVSHMEM has no standalone module here -- see batch_roihu_test.sh for why
# (it only ships bundled inside nvhpc, which would swap out gcc/openmpi).
export LD_LIBRARY_PATH="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem/lib:$LD_LIBRARY_PATH"

# shmem/shmem_overlap link against nvhpc's bundled HPCX MPI, not the system
# openmpi (ABI mismatch otherwise -- see ../suN_gauge/Makefile.test's
# NVHPC_MPI_DIR comment). Scoped to just those two labels in run_binary()
# below, not exported globally here, to avoid contaminating vanilla/overlap/
# ccl's MPI resolution.
HPCX_OMPI_DIR="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/hpcx/hpcx-2.25.1/ompi"

mkdir -p slurm_output slurm_errors

VANILLA_BIN=./hila_healthcheck_vanilla
OVERLAP_BIN=./hila_healthcheck_overlap
CCL_BIN=./build_ccl/hila_healthcheck_ccl
CCL_OVERLAP_BIN=./build_ccl_overlap/hila_healthcheck_ccl_overlap
SHMEM_BIN=./build_shmem/hila_healthcheck_shmem
SHMEM_OVERLAP_BIN=./build_shmem_overlap/hila_healthcheck_shmem_overlap

run_binary() {
    local label=$1 binary=$2 outfile=$3
    local wrap="./wrap_${label}_${SLURM_JOB_ID}.sh"
    local wrap_ld_library_path="$LD_LIBRARY_PATH"
    local wrap_extra_env=""
    case "$label" in
        *shmem*)
            wrap_ld_library_path="$HPCX_OMPI_DIR/lib:$LD_LIBRARY_PATH"
            # NVSHMEM_SYMMETRIC_SIZE: see suN_gauge/batch_roihu_test.sh for the
            # full rationale. Default heap size is fine for a one-shot self-test
            # but not sustained reuse; 16G starved UCX's rendezvous pool of GPU
            # memory on suN_gauge's production lattice, so 2G is the safe value
            # (plenty for hila_healthcheck's much smaller test lattices).
            wrap_extra_env="export OPAL_PREFIX=\"$HPCX_OMPI_DIR\"
export NVSHMEM_SYMMETRIC_SIZE=2G"
            ;;
    esac
    cat > "$wrap" <<EOF
#!/bin/bash
export LD_LIBRARY_PATH="$wrap_ld_library_path"
$wrap_extra_env
export PATH="$PATH"
export OMP_NUM_THREADS="$OMP_NUM_THREADS"
export OMP_PLACES="$OMP_PLACES"
export OMP_PROC_BIND="$OMP_PROC_BIND"
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
exec $binary
EOF
    chmod +x "$wrap"

    echo ""
    echo "--- Running $label ---"
    timeout 120 srun --chdir="$(pwd)" "$wrap" > "$outfile" 2>&1
    local rc=$?
    if [ $rc -eq 124 ]; then
        echo "FAIL: $label timed out after 120s (killed by timeout, not a clean exit)"
    fi
    if [ $rc -ne 0 ]; then
        echo "FAIL: $label exited with code $rc"
        tail -40 "$outfile"
    else
        echo "OK: $label finished cleanly"
    fi
    rm -f "$wrap"
    return $rc
}

echo "=========================================================="
echo "hila_healthcheck vanilla-vs-overlap run"
echo "Job $SLURM_JOB_ID  $(date)"
echo "=========================================================="

run_binary vanilla "$VANILLA_BIN" "./vanilla_${SLURM_JOB_ID}.out"
RC_V=$?

run_binary overlap "$OVERLAP_BIN" "./overlap_${SLURM_JOB_ID}.out"
RC_O=$?

run_binary ccl "$CCL_BIN" "./ccl_${SLURM_JOB_ID}.out"
RC_CCL=$?

run_binary ccl_overlap "$CCL_OVERLAP_BIN" "./ccl_overlap_${SLURM_JOB_ID}.out"
RC_CCL_OVERLAP=$?

run_binary shmem "$SHMEM_BIN" "./shmem_${SLURM_JOB_ID}.out"
RC_SHMEM=$?

run_binary shmem_overlap "$SHMEM_OVERLAP_BIN" "./shmem_overlap_${SLURM_JOB_ID}.out"
RC_SHMEM_OVERLAP=$?

echo ""
echo "=========================================================="
for label in vanilla overlap ccl ccl_overlap shmem shmem_overlap; do
    echo "$label FAIL lines:"
    grep -a '\*\*\*' "./${label}_${SLURM_JOB_ID}.out"
    echo ""
done
echo "=========================================================="
echo "vanilla exit $RC_V, overlap exit $RC_O, ccl exit $RC_CCL, ccl_overlap exit $RC_CCL_OVERLAP, shmem exit $RC_SHMEM, shmem_overlap exit $RC_SHMEM_OVERLAP"
