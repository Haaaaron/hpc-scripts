#!/bin/bash -l
# Build all six suN_gauge communication-backend binaries into
#   build/suN_gauge_{mpi,mpi_overlap,nccl,nccl_overlap,nvshmem,nvshmem_overlap}
#
# Each config is built independently (the plain Makefile uses a single build/
# dir, so we clean between configs and stash each binary, then collect them).
# Backend selection is passed via APP_OPTS on the make command line, which
# overrides the hand-toggled -DGPU_* lines in ./Makefile -- so you do NOT need
# to edit the app Makefile. roihu-gpu.mk auto-selects the toolchain:
#   mpi/nccl  -> system nvcc + openmpi (+ -lnccl for nccl)
#   nvshmem   -> nvhpc's bundled nvcc + HPCX MPI + NVSHMEM (ABI-matched)
#
# Run on a Roihu LOGIN node, from the suN_gauge dir:
#   bash build-all-backends.sh           # ~15 min (6 full builds, serial)
#   JOBS=4 bash build-all-backends.sh    # more parallel per build (watch login-node RAM)
#
# NOTE: the cuda module loaded here decides which libcufft the binaries need at
# runtime (e.g. cuda 13.0.x -> libcufft.so.12). The run/compare job MUST load the
# SAME modules, or you get "libcufft.so.NN: cannot open shared object file".
set -uo pipefail

export SINGULARITY_BIND="${SINGULARITY_BIND:-/projappl/project_2017849/haaaaron/projects}"
module load gcc openmpi cuda fftw nccl

JOBS=${JOBS:-2}
NCOL=${NCOL:-3}
BASE="-DNDIM=4 -DNCOLOR=$NCOL -DSUN_OVERRELAX_dFJ"

# sanity: hilapp must be the apptainer wrapper script, not a clobbered ELF
if head -c4 hilapp 2>/dev/null >/dev/null; then :; fi
if [ -e ../../hilapp/bin/hilapp ] && ! head -1 ../../hilapp/bin/hilapp | grep -q '^#!'; then
  echo "WARNING: hilapp/bin/hilapp is not a wrapper script (likely a clobbered x86_64 ELF)."
  echo "         If the build fails with 'cannot execute binary file', restore the wrapper:"
  echo "           printf '#!/bin/bash\\nexec apptainer exec %s/HILA/singularity/hilapp_local.sif /hilapp \"\$@\"\\n' \"\$SINGULARITY_BIND\" > ../../hilapp/bin/hilapp && chmod +x ../../hilapp/bin/hilapp"
fi

# name|extra backend defines
CONFIGS=(
  "mpi|"
  "mpi_overlap|-DGPU_OVERLAP_COMM"
  "nccl|-DGPU_CCL"
  "nccl_overlap|-DGPU_CCL -DGPU_OVERLAP_COMM"
  "nvshmem|-DGPU_SHMEM"
  "nvshmem_overlap|-DGPU_SHMEM -DGPU_OVERLAP_COMM"
)

STASH="$(pwd)/.bin_stash.$$"
mkdir -p "$STASH"
ok=""; failed=""
for cfg in "${CONFIGS[@]}"; do
  name="${cfg%%|*}"; defs="${cfg#*|}"
  echo ""
  echo "==================== building $name  ($defs) ===================="
  rm -rf build
  if make -j"$JOBS" ARCH=roihu-gpu APP_OPTS="$BASE $defs" && [ -x build/suN_gauge ]; then
    mv build/suN_gauge "$STASH/suN_gauge_$name"
    echo ">>> $name OK"
    ok="$ok $name"
  else
    echo "!!! $name FAILED"
    failed="$failed $name"
  fi
done

# collect all named binaries into build/ (leaves the last config's objects there)
mkdir -p build
cp "$STASH"/suN_gauge_* build/ 2>/dev/null
rm -rf "$STASH"

echo ""
echo "=========================================================="
echo "built:  $ok"
[ -n "$failed" ] && echo "FAILED: $failed"
echo "----------------------------------------------------------"
ls -la build/suN_gauge_* 2>/dev/null | awk '{print $5, $9}'
[ -n "$failed" ] && exit 1 || exit 0
