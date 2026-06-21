#!/bin/bash -l
#SBATCH --job-name=debug_bgdbg
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:08:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=2
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:2
#SBATCH -o ./slurm_output_debug_bgdbg_%j.txt
#SBATCH -e ./slurm_errors_debug_bgdbg_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda nccl
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
export OMP_PLACES=cores
export OMP_PROC_BIND=spread

BIN="$(pwd)/build_ccl/hila_healthcheck_ccl"
DBG="$(pwd)/debug_bgdbg_${SLURM_JOB_ID}"
mkdir -p "$DBG"
cp "$(pwd)/parameters" "$DBG/parameters"

wrap="$DBG/wrap.sh"
cat > "$wrap" <<EOF
#!/bin/bash
export PATH="$PATH"
export LD_LIBRARY_PATH="$LD_LIBRARY_PATH"
export OMP_NUM_THREADS="$OMP_NUM_THREADS"
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
exec "$BIN" > "$DBG/out_\${SLURM_PROCID}.txt" 2>&1
EOF
chmod +x "$wrap"

echo "=== block_gauge step-localization (ccl): job $SLURM_JOB_ID ==="
timeout 90 srun --chdir="$DBG" "$wrap"
echo "=== exit $? ==="
for r in 0 1; do
    echo ""; echo "##### rank $r: BGDBG markers + CUDA error tail #####"
    grep -aE "BGDBG|CUDA error|illegal|Field blocking|GaugeField blocking|blocked lattice" "$DBG/out_${r}.txt" 2>/dev/null | tail -20
done
