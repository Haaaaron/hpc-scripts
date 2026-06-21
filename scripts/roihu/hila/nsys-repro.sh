#!/bin/bash -l
#SBATCH --job-name=nsys_repro
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:05:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=4
#SBATCH --gres=gpu:gh200:1
#SBATCH -o ./slurm_output/nsys_repro_%j.txt
#SBATCH -e ./slurm_errors/nsys_repro_%j.txt

# Minimal isolation test: does `nsys` work on this node at all, independent
# of the suN_gauge MPI harness and CUDA cold-init theory? Three steps of
# increasing complexity so we know exactly where it breaks.

echo "=========================================================="
echo "nsys reproducer, job $SLURM_JOB_ID"
nsys --version
echo "=========================================================="

echo "--- Test 1: nsys profile on a plain CPU command (no GPU/CUDA at all) ---"
nsys profile --trace=osrt -o ./test_results_repro_${SLURM_JOB_ID}_sleep sleep 3
echo "exit: $?"
echo

echo "--- Test 2: nsys launch + start/stop two-phase workflow on the same plain command ---"
nsys launch --trace=osrt sleep 5 &
PID=$!
SESSION=""
for i in $(seq 1 10); do
    sleep 1
    SESSION=$(nsys sessions list 2>/dev/null | tail -n +2 | head -n1 | awk '{print $1}')
    [ -n "$SESSION" ] && break
done
echo "found session: '$SESSION' (pid $PID)"
if [ -n "$SESSION" ]; then
    nsys start --session="$SESSION" -o ./test_results_repro_${SLURM_JOB_ID}_sleep2
    echo "nsys start exit: $?"
fi
wait $PID
echo "process exit: $?"
[ -n "$SESSION" ] && nsys stop --session="$SESSION"
echo

echo "--- Test 3: nsys profile on nvidia-smi (touches the GPU via NVML, no CUDA context) ---"
nsys profile --trace=cuda,osrt -o ./test_results_repro_${SLURM_JOB_ID}_smi nvidia-smi
echo "exit: $?"
echo

echo "=========================================================="
echo "done"
echo "=========================================================="
