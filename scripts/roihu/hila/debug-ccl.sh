#!/bin/bash -l
#SBATCH --job-name=debug_ccl
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:05:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=2
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:2
#SBATCH -o ./slurm_output_debug_ccl_%j.txt
#SBATCH -e ./slurm_errors_debug_ccl_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda nccl

export NCCL_DEBUG=INFO
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}

wrap="./wrap_debug_ccl_${SLURM_JOB_ID}.sh"
cat > "$wrap" <<EOF
#!/bin/bash
export LD_LIBRARY_PATH="$LD_LIBRARY_PATH"
export PATH="$PATH"
export NCCL_DEBUG="$NCCL_DEBUG"
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
exec ./build_ccl/hila_healthcheck_ccl
EOF
chmod +x "$wrap"

echo "=== debug_ccl: NCCL_DEBUG=INFO standalone run, job $SLURM_JOB_ID ==="
srun --chdir="$(pwd)" "$wrap"
echo "=== exit $? ==="
rm -f "$wrap"
