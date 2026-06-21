#!/bin/bash -l
#SBATCH --job-name=suN_test
#SBATCH --account=<project>
#SBATCH --partition=gputest
#SBATCH --time=00:15:00
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=4
#SBATCH --cpus-per-task=72
#SBATCH --gres=gpu:gh200:4
#SBATCH -o ./slurm_output/suN_test_%j.txt
#SBATCH -e ./slurm_errors/suN_test_%j.txt
#SBATCH --exclude=rg[1116,1136,2108,3115,3116]
# /etc/profile.d/zz-csc-env.sh (which does the real Lmod + MODULEPATH setup
# on this cluster) skips itself entirely for non-interactive shells unless
# this is set -- without it, `#!/bin/bash -l` alone does NOT get a working
# `module` command in a batch job (fails "module: command not found", or
# even "MODULEPATH is undefined" if Lmod is sourced some other way without
# it). That failure shows up only in slurm_errors/, not the main -o output,
# so the job can look like it ran while every binary actually launched
# without LD_LIBRARY_PATH set (e.g. "error while loading shared libraries:
# libcufft.so.11"). Must be a #SBATCH directive (applied before the shell/its
# profile scripts start), not a later `export` in the script body. Confirmed
# working 2026-06-20.
#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes

# Do NOT `module purge` first: openmpi/cuda here are nested under a default
# gcc module (e.g. .../openmpi/5.0.10-.../gcc/14.3.0/...) that the normal CSC
# login profile auto-loads; purging wipes that gcc out from under them and
# "module load openmpi cuda" then fails ("module(s)... cannot be loaded as
# requested", with a hint to load gcc first). Just load on top of whatever
# the profile already defaulted to, same as a normal interactive shell.
module load openmpi cuda nccl

# NVSHMEM has no standalone module here -- it only ships bundled inside the
# nvhpc module, which would swap out the gcc/openmpi above. Point straight at
# nvhpc's bundled .so dir instead (matches Makefile.test's NVSHMEM_DIR).
export LD_LIBRARY_PATH="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem/lib:$LD_LIBRARY_PATH"

# shmem/shmem_overlap binaries link against nvhpc's bundled HPCX MPI instead
# of the system openmpi (ABI mismatch otherwise -- see Makefile.test's
# NVHPC_MPI_DIR comment). Scoped to just those two binaries' wrapper scripts
# in make_wrap() below -- NOT exported globally here, since prepending
# HPCX's libmpi.so.40 to LD_LIBRARY_PATH for every binary would risk vanilla/
# overlap/ccl picking up the wrong (ABI-mismatched) MPI at runtime.
HPCX_OMPI_DIR="/appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/hpcx/hpcx-2.25.1/ompi"

# Set NSYS=1 (e.g. `NSYS=1 sbatch batch_roihu_test.sh`) to wrap both binaries with
# `nsys profile` and capture a timeline (CUDA streams/kernels, NVTX, MPI, OS runtime)
# for each rank. Produces $OUTDIR/nsys_<label>_rank<N>.nsys-rep, viewable in the
# Nsight Systems GUI or via `nsys stats`.
NSYS=${NSYS:-0}
NSYS_BIN=${NSYS_BIN:-nsys}
# `nsys launch` (this nsys version) only accepts a restricted subset of
# profiling flags -- --sample and -o/--output are rejected there and must be
# given to `nsys start` instead, once attached to the running session.
NSYS_LAUNCH_OPTS=${NSYS_LAUNCH_OPTS:-"--trace=cuda,nvtx,osrt --cuda-event-trace=false"}
NSYS_START_OPTS=${NSYS_START_OPTS:-"--sample=none"}

export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
export OMP_PLACES=cores
export OMP_PROC_BIND=spread

mkdir -p slurm_output slurm_errors

if [ "$NSYS" = "1" ]; then
    # WARNING: nsys profiling is currently non-functional on this node/
    # cluster setup. `nsys`'s internal launch-probe handshake has a
    # hardcoded ~2s timeout and fails with
    # boost::wrapexcept<QuadDCommon::LogicException> / "Failed to probe the
    # process (sync)" -- confirmed via nsys_repro.sh that this happens even
    # for `nsys profile sleep 3` (no GPU/CUDA involved at all), so it is
    # NOT a CUDA cold-init issue despite the driver's "GPU initialization
    # took too long" warning. Likely a ptrace/sandboxing restriction in this
    # cluster's job environment (jobs build/run inside an Apptainer/
    # Singularity container -- see SINGULARITY_BIND in the Sanctioned
    # commands list of agent/global/agent-remote-ssh.md). The persistence-
    # mode attempt below and the per-rank warmup in make_wrap() are left in
    # place (harmless, possibly useful if the real cause turns out to be a
    # red herring) but did not fix it as of 2026-06-19. Don't re-attempt
    # GPU-warmup-flavored fixes without re-running nsys_repro.sh first.
    echo "Attempting to enable NVIDIA persistence mode on allocated GPUs..."
    nvidia-smi -pm 1 2>&1 || echo "nvidia-smi -pm 1 failed (likely needs root) -- continuing anyway"
fi

VANILLA_BIN=./build_vanilla/suN_gauge_vanilla
OVERLAP_BIN=./build_overlap/suN_gauge_overlap

# Optional extra binaries -- e.g. a main-branch vanilla build, or
# ccl/ccl_overlap/shmem/shmem_overlap variants -- each run once and compared
# against vanilla. Space-separated "label=path" tokens, e.g.:
#   EXTRA_BINS="ccl=./build_ccl/suN_gauge_ccl ccl_overlap=./build_ccl_overlap/suN_gauge_ccl_overlap"
# Empty by default (no extra runs/comparisons), so plain `sbatch
# batch_roihu_test.sh` behaves exactly as the original vanilla-vs-overlap test.
EXTRA_BINS=${EXTRA_BINS:-}

OUTDIR=./test_results_${SLURM_JOB_ID}
mkdir -p "$OUTDIR"

echo "=========================================================="
echo "suN_gauge correctness test"
echo "Job $SLURM_JOB_ID  $(date)"
echo "Vanilla : $VANILLA_BIN"
echo "Overlap : $OVERLAP_BIN"
for tok in $EXTRA_BINS; do
    echo "${tok%%=*} : ${tok#*=}"
done
echo "NSYS profiling : $NSYS"
echo "=========================================================="

# ── helper: make a per-rank CUDA wrapper ──────────────────────────────────────
make_wrap() {
    local binary=$1 wrap=$2 label=$3
    # shmem/shmem_overlap need HPCX's libmpi.so ahead of the system one on
    # LD_LIBRARY_PATH, and OPAL_PREFIX pointed at it for MCA plugin lookup --
    # scoped to just these two labels (see HPCX_OMPI_DIR comment above).
    local wrap_ld_library_path="$LD_LIBRARY_PATH"
    local wrap_extra_env=""
    case "$label" in
        *shmem*)
            wrap_ld_library_path="$HPCX_OMPI_DIR/lib:$LD_LIBRARY_PATH"
            # NVSHMEM_SYMMETRIC_SIZE: HILA never sets this (default heap size
            # is apparently fine for a one-shot comm self-test / hila_healthcheck's
            # diverse-but-shallow test suite, both of which pass), but the
            # default is too small under suN_gauge's sustained, repeated
            # Staplesum gathers across hundreds of trajectories -- without
            # this, shmem/shmem_overlap hang completely right after the RNG
            # seed line (no crash, no message, just stuck).
            # 16G (matching CCRCB's working reference) is too MUCH, though,
            # specifically for plain (non-overlap) shmem on this app's actual
            # production lattice size: confirmed via debug_shmem.sh
            # (NVSHMEM_DEBUG_SUBSYS=ALL) that with 16G reserved up front for
            # NVSHMEM's symmetric heap plus suN_gauge's own large field-data
            # GPU memory pool, there's not enough GPU memory left for UCX's
            # rendezvous-protocol pool (used by ordinary MPI calls like
            # Allreduce, since this binary links HPCX's bundled MPI) --
            # cuMemAlloc fails with out-of-memory and UCX just retries
            # forever, which looks identical to a hang from the outside.
            # 2G is enough to fix the original sustained-reuse problem while
            # leaving headroom for everything else.
            wrap_extra_env="export OPAL_PREFIX=\"$HPCX_OMPI_DIR\"
export NVSHMEM_SYMMETRIC_SIZE=2G"
            ;;
    esac
    if [ "$NSYS" = "1" ]; then
        # Only profile rank 0 -- one rank's CUDA/NVTX timeline is enough to see
        # bulk_stream/halo_stream overlap behavior.
        #
        # `nsys profile` performs a synchronous launch-probe with a short fixed
        # timeout, which loses the race against this node's slow GPU context init
        # and aborts with boost::wrapexcept<QuadDCommon::LogicException> /
        # "Failed to probe the process (sync)". Use the two-phase
        # launch/start/stop workflow instead: `nsys launch` execs the target
        # without that synchronous handshake; we attach with `nsys start` once
        # the process is actually up, then `nsys stop` to finalize the report.
        cat > "$wrap" <<EOF
#!/bin/bash
# srun-launched per-rank tasks weren't seeing the module-loaded
# LD_LIBRARY_PATH/PATH (cuda's libcufft.so.11 etc went missing -- "error while
# loading shared libraries"), even with the parent script's environment
# otherwise intact. Bake the values captured here, in the main script after
# \`module load\`, directly into the wrapper instead of relying on srun to
# propagate them.
export LD_LIBRARY_PATH="$wrap_ld_library_path"
$wrap_extra_env
export PATH="$PATH"
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
# Warm up *this* rank's actual assigned GPU (after the CUDA_VISIBLE_DEVICES
# remap above) before nsys tries to probe it -- the old job-level warmup ran
# before CUDA_VISIBLE_DEVICES was set per rank, so it likely touched the
# wrong device. nvidia-smi alone may not fully force driver/context init,
# but it's the cheap warmup available without a throwaway CUDA binary.
nvidia-smi > /dev/null 2>&1
if [ "\$SLURM_LOCALID" = "0" ]; then
    $NSYS_BIN launch $NSYS_LAUNCH_OPTS $binary &
    PID=\$!
    SESSION=""
    for i in \$(seq 1 20); do
        sleep 1
        SESSION=\$($NSYS_BIN sessions list 2>/dev/null | grep -w "\$PID" | awk '{print \$1}' | head -n1)
        if [ -z "\$SESSION" ]; then
            SESSION=\$($NSYS_BIN sessions list 2>/dev/null | tail -n +2 | head -n1 | awk '{print \$1}')
        fi
        [ -n "\$SESSION" ] && break
    done
    if [ -n "\$SESSION" ]; then
        # The session shows up in \`nsys sessions list\` as soon as the nsys
        # daemon registers it, well before the app's own CUDA context init
        # (slow on this node's cold GPU state) has finished. \`nsys start\`'s
        # attach does a synchronous probe with a hardcoded ~2s timeout, so
        # attaching immediately loses that race
        # (boost::wrapexcept<QuadDCommon::LogicException> /
        # "Failed to probe the process (sync)"). Give CUDA init a real head
        # start before attaching.
        echo "nsys: found session \$SESSION (pid \$PID), waiting for CUDA init..." >&2
        sleep \${NSYS_ATTACH_DELAY:-15}
        if kill -0 \$PID 2>/dev/null; then
            echo "nsys: attaching to session \$SESSION (pid \$PID)" >&2
            $NSYS_BIN start --session="\$SESSION" $NSYS_START_OPTS -o "$OUTDIR/nsys_${label}_rank0"
        else
            echo "nsys: WARNING process \$PID already exited before attach, no trace will be collected" >&2
            SESSION=""
        fi
    else
        echo "nsys: WARNING could not find a session to attach to, no trace will be collected" >&2
    fi
    wait \$PID
    RC=\$?
    if [ -n "\$SESSION" ]; then
        $NSYS_BIN stop --session="\$SESSION"
    fi
    exit \$RC
else
    exec $binary
fi
EOF
    else
        cat > "$wrap" <<EOF
#!/bin/bash
# See the NSYS branch above for why these are baked in rather than relying on
# srun to propagate the module-loaded environment.
export LD_LIBRARY_PATH="$wrap_ld_library_path"
$wrap_extra_env
export PATH="$PATH"
export CUDA_VISIBLE_DEVICES=\$SLURM_LOCALID
exec $binary
EOF
    fi
    chmod +x "$wrap"
}

run_binary() {
    local label=$1 binary=$2 outfile=$3
    local wrap="$OUTDIR/wrap_${label}.sh"
    make_wrap "$binary" "$wrap" "$label"

    echo ""
    echo "--- Running $label ---"
    srun --chdir="$(pwd)" "$wrap" > "$outfile" 2>&1
    local rc=$?
    if [ $rc -ne 0 ]; then
        echo "FAIL: $label exited with code $rc"
        tail -20 "$outfile"
    else
        echo "OK: $label finished cleanly"
    fi
    return $rc
}

# ── comparison helper: every MEAS field of two runs must agree within
# tolerance. Sets up *_meas.txt extracts as a side effect (kept around in
# $OUTDIR for manual inspection). ─────────────────────────────────────────────
TOLERANCE=1e-10

compare_meas() {
    local label_a=$1 file_a=$2 label_b=$3 file_b=$4
    local meas_a="$OUTDIR/${label_a}_meas.txt"
    local meas_b="$OUTDIR/${label_b}_meas.txt"
    grep '^MEAS ' "$file_a" > "$meas_a"
    grep '^MEAS ' "$file_b" > "$meas_b"

    echo "$label_a measurements:"
    cat "$meas_a"
    echo ""
    echo "$label_b measurements:"
    cat "$meas_b"
    echo ""

    local rc=0
    if grep -qiE 'nan|inf' "$meas_a"; then
        echo "FAIL: NaN/Inf detected in $label_a output"
        rc=1
    fi
    if grep -qiE 'nan|inf' "$meas_b"; then
        echo "FAIL: NaN/Inf detected in $label_b output"
        rc=1
    fi

    awk -v tol="$TOLERANCE" -v la="$label_a" -v lb="$label_b" '
    NR==FNR { a[NR]=$0; na=NR; next }
    {
        nb++
        if (nb > na) { print "FAIL: " lb " has more MEAS lines than " la; failed=1; exit 1 }
        split(a[nb], v)
        split($0, o)
        # fields: MEAS <plaq> <poly_real> <poly_imag>
        for (i=2; i<=NF; i++) {
            diff = v[i] - o[i]
            if (diff < 0) diff = -diff
            ref = (v[i] < 0 ? -v[i] : v[i])
            if (ref < tol) ref = tol
            if (diff/ref > tol) {
                printf "FAIL traj %d field %d: %s=%s %s=%s diff=%g\n", \
                       nb, i-1, la, v[i], lb, o[i], diff
                failed=1
                exit 1
            }
        }
        printf "OK traj %d: plaq=%s poly=(%s,%s)\n", nb, o[2], o[3], o[4]
    }
    END {
        if (failed) exit 1
        if (nb < na) { print "FAIL: " lb " has fewer MEAS lines than " la; exit 1 }
    }
    ' "$meas_a" "$meas_b"
    [ $? -ne 0 ] && rc=1
    return $rc
}

# ── run all binaries ──────────────────────────────────────────────────────────
run_binary vanilla "$VANILLA_BIN" "$OUTDIR/vanilla.out"
RC_V=$?

run_binary overlap "$OVERLAP_BIN" "$OUTDIR/overlap.out"
RC_O=$?

EXTRA_LABELS=()
declare -A RC_EXTRA
for tok in $EXTRA_BINS; do
    label=${tok%%=*}
    bin=${tok#*=}
    EXTRA_LABELS+=("$label")
    run_binary "$label" "$bin" "$OUTDIR/${label}.out"
    RC_EXTRA[$label]=$?
done

echo ""
echo "=========================================================="
echo "Comparison: vanilla vs overlap"
echo "=========================================================="
compare_meas "vanilla" "$OUTDIR/vanilla.out" "overlap" "$OUTDIR/overlap.out"
AWK_RC=$?

declare -A CMP_EXTRA_RC
for label in "${EXTRA_LABELS[@]}"; do
    echo ""
    echo "=========================================================="
    echo "Comparison: $label vs vanilla"
    echo "=========================================================="
    compare_meas "$label" "$OUTDIR/${label}.out" "vanilla" "$OUTDIR/vanilla.out"
    CMP_EXTRA_RC[$label]=$?
done

echo ""
echo "=========================================================="
echo "Timing"
echo "=========================================================="

# Per-trajectory wall time from "Measure_end N time T" lines.
# T is seconds since program start; successive differences give per-traj duration.
traj_stats() {
    local file=$1 label=$2
    awk -v label="$label" '
    /^Measure_end / {
        t = $NF + 0
        if (prev > 0) {
            dt = t - prev
            sum += dt; n++
            if (n==1 || dt<mn) mn=dt
            if (dt>mx) mx=dt
        }
        prev = t
    }
    END {
        if (n > 0)
            printf "%s: %d inter-traj intervals  avg=%.3f s  min=%.3f s  max=%.3f s\n", \
                   label, n, sum/n, mn, mx
        else
            print label ": no Measure_end lines found"
    }
    ' "$file"
}

traj_stats "$OUTDIR/vanilla.out" "vanilla"
traj_stats "$OUTDIR/overlap.out" "overlap"
for label in "${EXTRA_LABELS[@]}"; do
    traj_stats "$OUTDIR/${label}.out" "$label"
done

echo ""
echo "--- TIMER REPORT (rank 0) ---"
# Timer lines look like:  "Updates             :     14.123   20   0.706 s   0.456"
# Grep directly for the known labels; $3 is the total-seconds column.
TIMER_LABELS=(
    "Updates"
    "Measurements"
    "Heatbath"
    "Overrelax"
    "Staplesum"
    "MPI post receive"
    "MPI wait receive"
    "MPI wait send"
    "MPI send field"
)

printf "%-28s  %12s  %12s\n" "Timer" "vanilla (s)" "overlap (s)"
printf "%-28s  %12s  %12s\n" "----" "-----------" "-----------"
for label in "${TIMER_LABELS[@]}"; do
    vt=$(grep "^${label} " "$OUTDIR/vanilla.out" | awk '{print $3+0}')
    ot=$(grep "^${label} " "$OUTDIR/overlap.out" | awk '{print $3+0}')
    printf "%-28s  %12s  %12s\n" "$label" "${vt:-n/a}" "${ot:-n/a}"
done

echo ""
# Speedup from the Updates timer total (col 3 after splitting on whitespace)
get_updates_time() {
    grep '^Updates ' "$1" | awk '{print $3+0}'
}

VT=$(get_updates_time "$OUTDIR/vanilla.out")
OT=$(get_updates_time "$OUTDIR/overlap.out")

if [ -n "$VT" ] && [ -n "$OT" ] && awk "BEGIN{exit ($OT<=0)}"; then
    awk -v vt="$VT" -v ot="$OT" \
        'BEGIN { printf "Speedup (Updates timer): vanilla=%.3f s  overlap=%.3f s  ratio=%.3fx\n", vt, ot, vt/ot }'
fi

echo ""
echo "=========================================================="
ALL_OK=1
[ $RC_V -ne 0 ] && ALL_OK=0
[ $RC_O -ne 0 ] && ALL_OK=0
[ $AWK_RC -ne 0 ] && ALL_OK=0
for label in "${EXTRA_LABELS[@]}"; do
    [ "${RC_EXTRA[$label]}" -ne 0 ] && ALL_OK=0
    [ "${CMP_EXTRA_RC[$label]}" -ne 0 ] && ALL_OK=0
done

if [ $ALL_OK -eq 1 ]; then
    echo "RESULT: PASS -- all runs agree on all trajectories"
else
    echo "RESULT: FAIL"
    [ $RC_V -ne 0 ] && echo "  - vanilla run failed (exit $RC_V)"
    [ $RC_O -ne 0 ] && echo "  - overlap run failed (exit $RC_O)"
    [ $AWK_RC -ne 0 ] && echo "  - vanilla/overlap measurements differ"
    for label in "${EXTRA_LABELS[@]}"; do
        [ "${RC_EXTRA[$label]}" -ne 0 ] && echo "  - $label run failed (exit ${RC_EXTRA[$label]})"
        [ "${CMP_EXTRA_RC[$label]}" -ne 0 ] && echo "  - $label/vanilla measurements differ"
    done
fi
echo "=========================================================="
