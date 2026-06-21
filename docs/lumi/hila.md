# LUMI — HILA

Scripts for HILA (suN_gauge_twist) on LUMI (AMD MI250X, 8 GCDs/node).

!!! tip "GPU selection"
    LUMI uses `ROCR_VISIBLE_DEVICES` (not `CUDA_VISIBLE_DEVICES`). Both scripts
    generate a per-job `select_gpu` wrapper that sets this from `$SLURM_LOCALID`.

!!! tip "GPU-aware MPI"
    Both scripts set `MPICH_GPU_SUPPORT_ENABLED=1` and load `cray-mpich`.
    The muca script also sets `FI_CXI_RX_MATCH_MODE=software` for Slingshot stability.

---

## batch-suN-twist-lumi.sh — suN_gauge_twist production run { #batch-suN-twist }

Parameterised via positional args: `sbatch batch-suN-twist-lumi.sh <BETA> <TWIST> <VOL> <SURFACE_MEASURE> [flash|scratch]`

- Defaults to running on `/flash` (fast NVMe) and migrating to `/scratch` on completion
- Pass `scratch` as 5th arg to run directly on scratch (no migration)
- `USR1` trap handles Slurm timeout gracefully

```bash title="Usage"
sbatch batch-suN-twist-lumi.sh 1.85 1 8,8,8,8 argument flash
```

```bash title="scripts/lumi/hila/batch-suN-twist-lumi.sh" linenums="1"
--8<-- "scripts/lumi/hila/batch-suN-twist-lumi.sh"
```

---

## batch-suN-muca-lumi.sh — suN_gauge_twist multicanonical run { #batch-suN-muca }

MUCA (multicanonical) variant. Positional args: `<BETA> <SU_N> <Lx> <Ly> <Lz> <Lt> [flash|scratch]`

- Uses a config file at `$DEST_ROOT/configs/config-su<N>-LxLyLzLt-beta-<BETA>`
- Generates a per-job `select_gpu` wrapper in `./tmp/`
- Flash→scratch migration with `USR1` trap

```bash title="Usage"
sbatch batch-suN-muca-lumi.sh 1.85 8 10 10 20 6 flash
```

```bash title="scripts/lumi/hila/batch-suN-muca-lumi.sh" linenums="1"
--8<-- "scripts/lumi/hila/batch-suN-muca-lumi.sh"
```
