#!/bin/bash
#SBATCH --job-name=su4-twist
#SBATCH --account=<project>
#SBATCH -o ./slurm_output/output_%j.txt
#SBATCH -e ./slurm_errors/errors_%j.txt
#SBATCH --time=36:00:00
#SBATCH --partition=gpumedium
#SBATCH --ntasks-per-node=4
#SBATCH --nodes=1
#SBATCH --gres=gpu:a100:4
##SBATCH --time=0:10:00
##SBATCH --partition=gputest
##SBATCH --ntasks-per-node=2
##SBATCH --nodes=1
##SBATCH --gres=gpu:a100:2

module load cuda fftw openmpi/4.1.2-cuda

# --- Inputs ---
TEMP=$1
TWIST=$2
VOL=$3
SURFACE_MEASURE=$4
RUN_BASE_DIR=${TMP_DIR:-/tmp}

# --- Path Logic ---
IFS=',' read -r X Y Z T <<< "$VOL"
FOLDER_NAME="su4-$X-$Y-$Z-$T-twist-$TWIST"
#JOB_SUBDIR="beta-$TEMP-twist-$TWIST-$SLURM_JOB_ID"

# Final Destination on Scratch
DEST_ROOT="/scratch/rummukai/haaaaron/paper-data"
FINAL_DEST="$DEST_ROOT/$FOLDER_NAME"
CONFIG_FILE="$DEST_ROOT/configs/config-$FOLDER_NAME-beta-$TEMP-twist-$TWIST"

# Temporary Running Directory (Fast Storage)
CURRENT_RUN_DIR="$RUN_BASE_DIR/$FOLDER_NAME"
SUBMIT_DIR="/projappl/rummukai/haaaaron/projects/suN-gauge-twist-surface"
# --- Initialization ---
mkdir -p "$CURRENT_RUN_DIR"
mkdir -p "$DEST_ROOT/configs"
mkdir -p "$DEST_ROOT/$FOLDER_NAME"

move_data() {
    if [ -d "$CURRENT_RUN_DIR" ]; then
        echo "[$(date)] Moving data from fast storage to $FINAL_DEST"
        # Using rsync or mv. rsync is safer across filesystems.
        mkdir -p "$FINAL_DEST"
        cp -r "$CURRENT_RUN_DIR/." "$FINAL_DEST/" && rm -rf "$CURRENT_RUN_DIR"
    fi
}

# Trap signals (like job timeouts) to ensure data is moved before the job kills
trap 'echo "Signal caught!"; move_data; exit 1' USR1 TERM

# --- Execution ---
MEASURE_FLAG=""
case "$SURFACE_MEASURE" in
    "argument") MEASURE_FLAG="-measure-by-argument 1" ;;
    "absolute") MEASURE_FLAG="-measure-by-absolute 1" ;;
    "none")     MEASURE_FLAG="" ;;
esac

echo "[$(date)] Starting execution in $CURRENT_RUN_DIR"

# Run the simulation
# Note: Ensure ./build/... exists relative to where you launch sbatch
srun $SUBMIT_DIR/build/suN_gauge_twist \
    -beta "$TEMP" \
    -twist "$TWIST" \
    -lsize "$X" "$Y" "$Z" "$T" \
    -out-folder "$CURRENT_RUN_DIR/" \
    $MEASURE_FLAG \
    >> "$CURRENT_RUN_DIR/out-beta-$TEMP-$SLURM_JOB_ID.txt" 2>&1

# --- Final Migration ---
echo "[$(date)] Job finished normally."
move_data
