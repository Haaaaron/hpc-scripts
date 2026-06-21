#!/bin/bash -l
#SBATCH --job-name=debug_sanit
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:14:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=2
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:2
#SBATCH -o ./slurm_output_debug_sanit_%j.txt
#SBATCH -e ./slurm_errors_debug_sanit_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda nccl
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
export OMP_PLACES=cores
export OMP_PROC_BIND=spread
SANIT="/appl/soft/spack/core/v2026_03/aarch64/g14cu129_eg/install_dir/neoverse_v2/none-none/cuda-12.9.1-jrfquv/bin/compute-sanitizer"
BIN="$(pwd)/build_ccl/hila_healthcheck_ccl"
DBG="$(pwd)/debug_sanit_${SLURM_JOB_ID}"
mkdir -p "$DBG"
# Smaller lattice to reach the blocked-lattice test fast under the (slow)
# sanitizer; still divisible by 2 so block() works the same way.
printf 'lattice size   24,24,24\nrandom seed    0\n' > "$DBG/parameters"

wrap="$DBG/wrap.sh"
cat > "$wrap" <<EOF
#!/bin/bash
export PATH="$PATH"
export LD_LIBRARY_PATH="$LD_LIBRARY_PATH"
export OMP_NUM_THREADS="$OMP_NUM_THREADS"
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
# Silence UCX's CUDA-context probing under the sanitizer (benign
# CUDA_ERROR_INVALID_CONTEXT noise from cuda-aware MPI at init). The NCCL
# gather + compute kernels (the actual suspects) are unaffected.
export UCX_TLS=^cuda_copy,cuda_ipc,gdr_copy
rank=\${SLURM_PROCID:-0}
exec "$SANIT" --tool memcheck --print-limit 2 "$BIN" \
   > "$DBG/sanit_\${rank}.txt" 2>&1
EOF
chmod +x "$wrap"

echo "=== compute-sanitizer memcheck on ccl blocked-lattice: job $SLURM_JOB_ID ==="
timeout 700 srun --chdir="$DBG" "$wrap"
echo "=== exit $? ==="
for r in 0 1; do
    echo ""
    echo "################## rank $r ##################"
    echo "-- progress (last test reached) --"
    grep -an "blocked lattice\|blocking test\|unblocking" "$DBG/sanit_${r}.txt" 2>/dev/null | tail -4
    echo "-- first Invalid access block (kernel + first frames) --"
    awk '/Invalid .*(read|write|access)/{p=1} p{print; n++} n>=22{exit}' "$DBG/sanit_${r}.txt" 2>/dev/null
    echo "-- ERROR SUMMARY --"
    grep -a "ERROR SUMMARY" "$DBG/sanit_${r}.txt" 2>/dev/null | tail -1
done
