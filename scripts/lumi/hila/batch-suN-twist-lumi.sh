#!/bin/bash -l
#SBATCH -J su8-paper-data
#SBATCH -o ./slurm_output/output_%j.txt
#SBATCH -e ./slurm_errors/errors_%j.txt
#SBATCH --account=<project>
#SBATCH --signal=B:USR1@60 

# # # ## Test run
# #SBATCH --partition=dev-g
# #SBATCH --nodes=2
# #SBATCH --ntasks=16
# #SBATCH --ntasks-per-node=8
# #SBATCH --gpus-per-node=8
# #SBATCH --time 1:00:00

#Small run
# #SBATCH --partition=small-g
# #SBATCH --nodes=1
# #SBATCH --ntasks=8
# #SBATCH --ntasks-per-node=8
# #SBATCH --gpus-per-node=8
# #SBATCH --time 12:00:00
# #SBATCH --mem=0

#Standard run
#SBATCH --partition=standard-g
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=8
#SBATCH --gpus-per-node=8
#SBATCH --time 30:00:00
#SBATCH --mem=0


export PE_LD_LIBRARY_PATH=system
module load LUMI/25.03 partition/G PrgEnv-cray cce/20.0.0 cray-python cray-mpich/9.0.1 cray-fftw rocm/6.3.4 craype-x86-trento craype-accel-amd-gfx90a
export MPICH_GPU_SUPPORT_ENABLED=1

# --- Inputs ---
TEMP=$1
TWIST=$2
VOL=$3
SURFACE_MEASURE=$4
LOCATION_MODE=${5:-flash} # Defaults to flash if $5 is empty
CPU_BIND="map_cpu:49,57,17,25,1,9,33,41"

# --- Path Logic ---
IFS=',' read -r X Y Z T <<< "$VOL"
FOLDER_NAME="su4-$X-$Y-$Z-$T"
JOB_SUBDIR="beta-$TEMP-twist-$TWIST-$SLURM_JOB_ID"

# Root directories
DEST_ROOT="/scratch/project_462000949/paper"
FLASH_ROOT="/flash/project_462000949"

# Determine where we are actually running
if [ "$LOCATION_MODE" == "scratch" ]; then
    CURRENT_RUN_DIR="$DEST_ROOT/$FOLDER_NAME/$JOB_SUBDIR"
    MIGRATE_REQUIRED=false
else
    CURRENT_RUN_DIR="$FLASH_ROOT/$FOLDER_NAME/$JOB_SUBDIR"
    MIGRATE_REQUIRED=true
fi

# Final destination remains the same (scratch)
FINAL_DEST="$DEST_ROOT/$FOLDER_NAME/$JOB_SUBDIR"
CONFIG_FILE="$DEST_ROOT/configs/config-$FOLDER_NAME-beta-$TEMP-twist-$TWIST"

# --- Initialization ---
mkdir -p "$CURRENT_RUN_DIR"
mkdir -p "$DEST_ROOT/configs"
mkdir -p "$DEST_ROOT/$FOLDER_NAME"

cat << EOF > select_gpu
#!/bin/bash
export ROCR_VISIBLE_DEVICES=\$SLURM_LOCALID
exec \$*
EOF
chmod +x ./select_gpu

# --- Cleanup/Migration Function ---
move_data() {
    if [ "$MIGRATE_REQUIRED" = true ] && [ -d "$CURRENT_RUN_DIR" ]; then
        echo "[$(date)] Moving data from $CURRENT_RUN_DIR to $FINAL_DEST"
        mv "$CURRENT_RUN_DIR" "$FINAL_DEST"
    else
        echo "[$(date)] Data already at destination or no migration needed."
    fi
}

cleanup() {
    echo "[$(date)] SIGNAL RECEIVED: Handling data..."
    move_data
    exit 1
}

trap 'echo "Timeout!"; cleanup; kill $SRUN_PID' USR1

# --- Execution ---
MEASURE_FLAG=""
case "$SURFACE_MEASURE" in
    "argument") MEASURE_FLAG="-measure-by-argument 1" ;;
    "absolute") MEASURE_FLAG="-measure-by-absolute 1" ;;
    "none")     MEASURE_FLAG="" ;;
esac

srun ./select_gpu ./build/suN_gauge_twist \
    -beta "$TEMP" \
    -twist "$TWIST" \
    -lsize "$X" "$Y" "$Z" "$T" \
    -config "$CONFIG_FILE" \
    -out-folder "$CURRENT_RUN_DIR/" \
    $MEASURE_FLAG \
    #>> "$CURRENT_RUN_DIR/out-$TEMP.txt" &

SRUN_PID=$!
wait $SRUN_PID

# --- Final Migration ---
echo "[$(date)] Job finished normally."
move_data
