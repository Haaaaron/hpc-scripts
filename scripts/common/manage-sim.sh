#!/bin/bash
# Usage: ./manage_sim.sh <SU_N> <VOLUME> <TARGET_DIR> <BATCH_SCRIPT> [SETS...]
# SETS format: "BETA MAX_OP [DI_C_INIT [DI_C_MIN]]"
# VOLUME format: "Lx,Ly,Lz,Lt"  (comma-separated, no spaces)
#
# Supported environment overrides for SLURM:
# SLURM_PARTITION, SLURM_NODES, SLURM_TIME, SLURM_GPUS_PER_NODE, SLURM_NTASKS_PER_NODE

SU_N=$1
VOLUME=$2
TARGET_DIR=$3
BATCH_SCRIPT=$4
shift 4
SETS=("$@")

if [ -z "$BATCH_SCRIPT" ]; then
    echo "Usage: $0 <SU_N> <VOLUME> <TARGET_DIR> <BATCH_SCRIPT> [SETS...]"
    exit 1
fi

# Split volume into individual dimensions here — avoids passing comma strings to sbatch
IFS=',' read -r LX LY LZ LT <<< "$VOLUME"

if [ -z "$LX" ] || [ -z "$LY" ] || [ -z "$LZ" ] || [ -z "$LT" ]; then
    echo "ERROR: Could not parse volume '$VOLUME' into Lx,Ly,Lz,Lt"
    exit 1
fi

TEMPLATE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "Managing simulation in $TARGET_DIR (volume ${LX}x${LY}x${LZ}x${LT})..."

# Sync from template to target, excluding mutable data
rsync -a --exclude="weight_files*/" \
         --exclude="slurm_output/" \
         --exclude="slurm_errors/" \
         --exclude="output/" \
         --exclude="errors/" \
         --exclude="images/" \
         --exclude="configs/" \
         --exclude="muca_parameters/" \
         --exclude="tmp/" \
         --exclude="su*-*/" \
         --exclude="*.swp" \
         --exclude="select_gpu_*" \
         --exclude="out*.txt" \
         "$TEMPLATE_DIR/" "$TARGET_DIR/"

cd "$TARGET_DIR" || exit 1

# Update parameters file for the correct volume
sed -i -E "s/^lattice size.*/lattice size                   ${LX}, ${LY}, ${LZ}, ${LT}/" parameters

# Update batch files based on provided environment variables
for batch_file in batch-files/*.sh; do
    if [ -f "$batch_file" ]; then
        [ -n "$SLURM_PARTITION" ]       && sed -i -E "s/^#SBATCH --partition=.*/#SBATCH --partition=$SLURM_PARTITION/" "$batch_file"
        [ -n "$SLURM_NODES" ]           && sed -i -E "s/^#SBATCH --nodes=.*/#SBATCH --nodes=$SLURM_NODES/" "$batch_file"
        [ -n "$SLURM_TIME" ]            && sed -i -E "s/^#SBATCH --time( |=).*/#SBATCH --time=$SLURM_TIME/" "$batch_file"
        [ -n "$SLURM_GPUS_PER_NODE" ]   && sed -i -E "s/^#SBATCH --gpus-per-node=.*/#SBATCH --gpus-per-node=$SLURM_GPUS_PER_NODE/" "$batch_file"
        [ -n "$SLURM_NTASKS_PER_NODE" ] && sed -i -E "s/^#SBATCH --ntasks-per-node=.*/#SBATCH --ntasks-per-node=$SLURM_NTASKS_PER_NODE/" "$batch_file"
    fi
done

# Create required directories
mkdir -p muca_parameters slurm_output slurm_errors tmp configs

VOL_STR="${LX}x${LY}x${LZ}x${LT}"

# Iterate over sets and submit jobs
for set_info in "${SETS[@]}"; do
    # Skip empty entries (can arise from pipe-delimited grouping in the launcher)
    [ -z "$set_info" ] && continue

    read -r BETA MAX_OP DI_C_INIT DI_C_MIN <<< "$set_info"
    [ -z "$BETA" ] && continue

    if [ -n "$MAX_OP" ]; then
        ./generate_muca_params.sh "$BETA" "$MAX_OP" "$DI_C_INIT" "$DI_C_MIN"
        echo "Generated muca params: Beta=$BETA, MAX_OP=$MAX_OP, C_init=${DI_C_INIT:-0.5}, C_min=${DI_C_MIN:-0.0005}"
    fi

    JOB_NAME="su${SU_N}-${VOL_STR}-b${BETA}"
    # Pass dimensions as separate args — SLURM can misinterpret comma-containing strings
    sbatch -J "$JOB_NAME" "$BATCH_SCRIPT" "$BETA" "$SU_N" "$LX" "$LY" "$LZ" "$LT" "scratch"
done
