#!/bin/bash -l
#SBATCH -J su3-muca
#SBATCH -o ./slurm_output/output_%j.txt
#SBATCH -e ./slurm_errors/errors_%j.txt
#SBATCH --account=<project>
#SBATCH --signal=B:USR1@60

#Standard run
#SBATCH --partition=standard-g
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=8
#SBATCH --gpus-per-node=8
#SBATCH --time 36:00:00
#SBATCH --mem=0

export PE_LD_LIBRARY_PATH=system
module load LUMI/25.03 partition/G PrgEnv-cray cce/20.0.0 cray-python cray-mpich/9.0.1 cray-fftw rocm/6.3.4 craype-x86-trento craype-accel-amd-gfx90a
export MPICH_GPU_SUPPORT_ENABLED=1
export FI_CXI_RX_MATCH_MODE=software

# --- Inputs ---
TEMP=$1
SU_N=$2
X=$3
Y=$4
Z=$5
T=$6
LOCATION_MODE=${7:-flash}  # defaults to flash if not provided

CPU_BIND="map_cpu:49,57,17,25,1,9,33,41"

# --- Path logic ---
FOLDER_NAME="su${SU_N}-${X}-${Y}-${Z}-${T}"
JOB_SUBDIR="${X}-${Y}-${Z}-${T}"

DEST_ROOT="/scratch/<project>/paper"
FLASH_ROOT="/flash/<project>"

if [ "$LOCATION_MODE" == "scratch" ]; then
    CURRENT_RUN_DIR="$DEST_ROOT/$FOLDER_NAME/$JOB_SUBDIR"
    MIGRATE_REQUIRED=false
else
    CURRENT_RUN_DIR="$FLASH_ROOT/$FOLDER_NAME/$JOB_SUBDIR"
    MIGRATE_REQUIRED=true
fi

FINAL_DEST="$DEST_ROOT/$FOLDER_NAME/$JOB_SUBDIR"
CONFIG_FILE="$DEST_ROOT/configs/config-${FOLDER_NAME}-beta-${TEMP}"

# --- Initialization ---
mkdir -p "$CURRENT_RUN_DIR"
mkdir -p "$DEST_ROOT/configs"
mkdir -p "$DEST_ROOT/$FOLDER_NAME"
mkdir -p "tmp"

WRAPPER_SCRIPT="./tmp/select_gpu_${SLURM_JOB_ID}"

cat << EOF > "$WRAPPER_SCRIPT"
#!/bin/bash
export ROCR_VISIBLE_DEVICES=\$SLURM_LOCALID
exec \$*
EOF
chmod +x "$WRAPPER_SCRIPT"

# --- Cleanup/migration function ---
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
    rm -f "$WRAPPER_SCRIPT"
    exit 1
}

trap 'echo "Timeout!"; cleanup; kill $SRUN_PID' USR1

# --- Execution ---
srun "$WRAPPER_SCRIPT" ./build/suN_gauge_twist \
    -beta "$TEMP" \
    -lsize "$X" "$Y" "$Z" "$T" \
    -config "$CONFIG_FILE" \
    -out-folder "$CURRENT_RUN_DIR/" \
    >> "$CURRENT_RUN_DIR/out-beta-${TEMP}.txt" &

SRUN_PID=$!
wait $SRUN_PID

# --- Final migration and cleanup ---
echo "[$(date)] Job finished normally."
move_data
rm -f "$WRAPPER_SCRIPT"
