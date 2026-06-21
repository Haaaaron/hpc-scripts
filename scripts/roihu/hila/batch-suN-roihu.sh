#!/bin/bash -l
#SBATCH --job-name=suN_run
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:15:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=2
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:2
#SBATCH -o ./slurm_output/suN_%j.txt
#SBATCH -e ./slurm_errors/suN_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]

module load openmpi cuda

export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
export OMP_PLACES=cores
export OMP_PROC_BIND=spread

mkdir -p slurm_output slurm_errors

# -------- config --------
export BINARY=./build/suN_gauge
export BTDIR=./gdb_bt_${SLURM_JOB_ID}
WRAP="$BTDIR/wrap.sh"
mkdir -p "$BTDIR"

# Select run mode: "vanilla", "sanitizer", or "gdb"
MODE=${MODE:-"vanilla"}

echo "=========================================================="
echo "Starting job $SLURM_JOB_ID in MODE: $MODE"
echo "=========================================================="

if [ "$MODE" == "vanilla" ]; then
    # ---------------------------------------------------------
    # OPTION 1: VANILLA RUN
    # ---------------------------------------------------------
    cat > "$WRAP" <<'EOF'
#!/bin/bash
export CUDA_VISIBLE_DEVICES=$SLURM_LOCALID
exec "$BINARY"
EOF
    chmod +x "$WRAP"

    srun "$WRAP"

elif [ "$MODE" == "sanitizer" ]; then
    # ---------------------------------------------------------
    # OPTION 2: COMPUTE-SANITIZER RUN (Memory debugging)
    # ---------------------------------------------------------
    cat > "$WRAP" <<'EOF'
#!/bin/bash
export CUDA_VISIBLE_DEVICES=$SLURM_LOCALID
# compute-sanitizer tracks illegal memory accesses, OOB errors, and leaks
exec compute-sanitizer --tool memcheck "$BINARY"
EOF
    chmod +x "$WRAP"

    srun "$WRAP"

elif [ "$MODE" == "gdb" ]; then
    # ---------------------------------------------------------
    # OPTION 3: SMART GDB WATCHDOG RUN (Hang debugging)
    # ---------------------------------------------------------
    HANG_WAIT=${HANG_WAIT:-90}

    cat > "$WRAP" <<'EOF'
#!/bin/bash
export CUDA_VISIBLE_DEVICES=$SLURM_LOCALID
echo "$SLURM_PROCID $$ $(hostname)" > "$BTDIR/pid.$SLURM_PROCID"
exec "$BINARY"
EOF
    chmod +x "$WRAP"

    echo "Launching $BINARY on $SLURM_NTASKS ranks; hang watchdog = ${HANG_WAIT}s"
    srun "$WRAP" &
    SRUN_PID=$!

    echo "Waiting for program to hang or finish..."

    for (( i=0; i<HANG_WAIT; i++ )); do
        if ! kill -0 "$SRUN_PID" 2>/dev/null; then
            echo "=========================================================="
            echo "ERROR: The program finished or CRASHED early (at ${i} seconds)!"
            echo "It did NOT hang. Check the SLURM error log for crash details."
            echo "Try running in 'sanitizer' mode to catch the crash."
            echo "=========================================================="
            exit 1
        fi
        sleep 1
    done

    echo "Program is still running after $HANG_WAIT seconds. Assuming a hang, attaching GDB..."

    GDB_CMDS="$BTDIR/cmds.gdb"
    cat > "$GDB_CMDS" <<'EOF'
set pagination off
set confirm off
set print pretty on
echo \n==== HOST THREADS (all) ====\n
thread apply all bt
echo \n==== HOST THREADS (full, frame locals) ====\n
thread apply all bt full
echo \n==== CUDA KERNELS ====\n
info cuda kernels
echo \n==== CUDA THREADS ====\n
info cuda threads
echo \n==== done ====\n
detach
quit
EOF

    shopt -s nullglob
    found=0
    for f in "$BTDIR"/pid.*; do
        found=1
        read -r procid pid host < "$f"
        echo "Attaching cuda-gdb to rank $procid (pid $pid on $host)"
        cuda-gdb -batch -p "$pid" -x "$GDB_CMDS" \
            > "$BTDIR/backtrace_rank${procid}.txt" 2>&1 \
            || echo "  cuda-gdb attach to pid $pid returned non-zero (see backtrace_rank${procid}.txt)"
    done

    if [ "$found" = 0 ]; then
        echo "WARNING: no pid.* files found in $BTDIR -- did the ranks start?"
    fi

    echo "Backtraces written to $BTDIR/"

    kill "$SRUN_PID" 2>/dev/null
    scancel "$SLURM_JOB_ID"

else
    echo "Invalid MODE: $MODE. Choose 'vanilla', 'sanitizer', or 'gdb'."
    exit 1
fi
