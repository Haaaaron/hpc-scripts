#!/bin/bash
# ==============================================================================
# nsys-mpi-wrapper.sh — Rank-0-only nsys profiler wrapper for MPI launches
#
# Purpose:
#   Run nsys profile on MPI rank 0 only; all other ranks run the application
#   directly. Designed to be used as an srun wrapper, e.g.:
#
#       srun --ntasks=8 nsys-mpi-wrapper.sh ./my_app [app_args...]
#
#   or in a batch script:
#       #SBATCH ...
#       srun nsys-mpi-wrapper.sh ./my_app
#
# Environment variables (all optional):
#   NSYS_OUT_DIR   Directory for .nsys-rep output (default: current dir)
#   NSYS_RANKS     Space-separated list of ranks to profile (default: "0")
#                  e.g. NSYS_RANKS="0 1" to profile ranks 0 and 1
#   NSYS_TRACE     Comma-separated trace flags (default: cuda,mpi,nvtx,osrt)
#   NSYS_EXTRA     Extra flags passed verbatim to nsys profile
#
# Rank detection:
#   Supports OpenMPI (OMPI_COMM_WORLD_RANK), PMIx (PMIX_RANK),
#   and Slurm native (SLURM_PROCID).
#
# Output:
#   $NSYS_OUT_DIR/nsys_rank<N>.nsys-rep  — profile report
#   $NSYS_OUT_DIR/output_rank<N>.txt     — stdout/stderr per rank
#
# Dependencies: nsys (Nsight Systems), available in PATH
# ==============================================================================

set -euo pipefail

# --- Detect MPI rank ---------------------------------------------------------
if   [ -n "${OMPI_COMM_WORLD_RANK:-}" ]; then RANK=$OMPI_COMM_WORLD_RANK
elif [ -n "${PMIX_RANK:-}" ];            then RANK=$PMIX_RANK
elif [ -n "${SLURM_PROCID:-}" ];         then RANK=$SLURM_PROCID
else RANK=0
fi

# --- Config ------------------------------------------------------------------
OUT_DIR=$(readlink -f "${NSYS_OUT_DIR:-.}")
mkdir -p "$OUT_DIR"

# Ranks to profile (default: 0 only)
PROFILE_RANKS=${NSYS_RANKS:-"0"}
TRACE=${NSYS_TRACE:-"cuda,mpi,nvtx,osrt"}
EXTRA=${NSYS_EXTRA:-""}

# --- Check if this rank should be profiled -----------------------------------
SHOULD_PROFILE=false
for r in $PROFILE_RANKS; do
    if [ "$RANK" -eq "$r" ]; then
        SHOULD_PROFILE=true
        break
    fi
done

# --- Run ---------------------------------------------------------------------
if [ "$SHOULD_PROFILE" = "true" ]; then
    echo "[Rank ${RANK}] nsys profiling → ${OUT_DIR}/nsys_rank${RANK}"
    # shellcheck disable=SC2086
    nsys profile \
        --trace="$TRACE" \
        --force-overwrite=true \
        --wait=all \
        --output="${OUT_DIR}/nsys_rank${RANK}" \
        $EXTRA \
        "$@" \
        2>&1 | tee -a "${OUT_DIR}/output_rank${RANK}.txt"
    exit "${PIPESTATUS[0]}"
else
    # Non-profiled ranks: run directly, capture output separately
    "$@" > "${OUT_DIR}/output_rank${RANK}.txt" 2>&1
    exit $?
fi
