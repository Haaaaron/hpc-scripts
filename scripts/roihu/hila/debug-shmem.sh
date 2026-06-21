#!/bin/bash -l
#SBATCH --job-name=debug_shmem
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:05:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=2
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:2
#SBATCH -o ./slurm_output_debug_shmem_%j.txt
#SBATCH -e ./slurm_errors_debug_shmem_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda

export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}

# Same NVSHMEM/HPCX paths as batch_healthcheck.sh's *shmem* case.
NVSHMEM_LIB="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem/lib"
HPCX_OMPI_DIR="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/hpcx/hpcx-2.25.1/ompi"

ulimit -c unlimited

# PMIx/UCX-launch hypothesis is dead (job 106185: all 4 variants identical,
# and the original bootstrap SIGSEGV is independently fixed now -- see
# hila_gpu.cpp's attr.mpi_comm fix). New target: NVSHMEM prints "API called
# before NVSHMEM initialization has completed" (nvshmemx_quiet_on_stream,
# called from inside NVSHMEM itself, not directly by HILA) right around the
# GPU memory pool's nvshmem_malloc, then the binary exits 255 silently later,
# right after FFT setup, before any test prints. Two additions vs the last
# attempt: NVSHMEM_DEBUG_SUBSYS=ALL (TRACE alone produced zero extra output
# last time -- it needs a subsystem filter), and CUDA_LAUNCH_BLOCKING=1 (forces
# synchronous kernel execution so a silently-deferred async GPU fault gets
# reported at the actual failing call instead of surfacing later unexplained).
wrap="./wrap_debug_shmem_${SLURM_JOB_ID}.sh"
base_ld_library_path="$HPCX_OMPI_DIR/lib:$NVSHMEM_LIB:$LD_LIBRARY_PATH"
cat > "$wrap" <<EOF
#!/bin/bash
ulimit -c unlimited
export LD_LIBRARY_PATH="$base_ld_library_path"
export OPAL_PREFIX="$HPCX_OMPI_DIR"
export PATH="$PATH"
export OMP_NUM_THREADS="$OMP_NUM_THREADS"
export NVSHMEM_DEBUG=TRACE
export NVSHMEM_DEBUG_SUBSYS=ALL
export CUDA_LAUNCH_BLOCKING=1
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
exec ./build_shmem/hila_healthcheck_shmem
EOF
chmod +x "$wrap"

outfile="./debug_shmem_${SLURM_JOB_ID}.out"
echo "=== debug_shmem: job $SLURM_JOB_ID, NVSHMEM_DEBUG_SUBSYS=ALL + CUDA_LAUNCH_BLOCKING=1 ==="
timeout 60 srun --chdir="$(pwd)" "$wrap" > "$outfile" 2>&1
rc=$?
echo "=== exit $rc ==="
cat "$outfile"
rm -f "$wrap"
