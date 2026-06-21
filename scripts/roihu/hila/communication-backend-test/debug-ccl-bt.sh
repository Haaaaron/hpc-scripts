#!/bin/bash -l
#SBATCH --job-name=debug_ccl_bt
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:08:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=2
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:2
#SBATCH -o ./slurm_output_debug_ccl_bt_%j.txt
#SBATCH -e ./slurm_errors_debug_ccl_bt_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

module load openmpi cuda nccl
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
export OMP_PLACES=cores
export OMP_PROC_BIND=spread
ulimit -c unlimited

# Backtrace the ccl hang in hila_healthcheck's GaugeField blocking test
# (block_gauge_to_current_lattice -> neighbour gather on the switched/parent
# lattice). Launch as child, wait past the pre-blocking tests, gdb-dump stacks.
BIN="$(pwd)/build_ccl/hila_healthcheck_ccl"
DBG="$(pwd)/debug_ccl_bt_${SLURM_JOB_ID}"
mkdir -p "$DBG"
cp "$(pwd)/parameters" "$DBG/parameters"   # healthcheck reads ./parameters from cwd
wrap="$DBG/wrap.sh"
cat > "$wrap" <<EOF
#!/bin/bash
ulimit -c unlimited
export PATH="$PATH"
export LD_LIBRARY_PATH="$LD_LIBRARY_PATH"
export OMP_NUM_THREADS="$OMP_NUM_THREADS"
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
rank=\${SLURM_PROCID:-0}
GDB=\$(command -v gdb || command -v cuda-gdb)
"$BIN" > "$DBG/app_\${rank}.out" 2>&1 &
app_pid=\$!
sleep 70
{
  echo "=== rank \$rank pid \$app_pid gdb=\$GDB ==="
  if [ -n "\$GDB" ]; then
    "\$GDB" -p \$app_pid -batch -ex "set pagination off" -ex "thread apply all bt" 2>&1
  fi
} > "$DBG/bt_rank\${rank}.txt" 2>&1
kill -9 \$app_pid 2>/dev/null
EOF
chmod +x "$wrap"

echo "=== ccl gdb backtrace: job $SLURM_JOB_ID ==="
timeout 130 srun --chdir="$DBG" "$wrap"
echo "=== exit $? ==="
for f in "$DBG"/bt_rank*.txt; do
    echo ""; echo "################## $f ##################"; cat "$f"
done
echo ""
echo "=== rank0 app tail (last test before hang) ==="
grep -av "^\[" "$DBG/app_0.out" 2>/dev/null | tail -6
