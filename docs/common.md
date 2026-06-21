# Common Helpers

Machine-agnostic scripts with no `#SBATCH` headers. Can be used on any cluster.

| Script | Purpose |
|---|---|
| `nsys-mpi-wrapper.sh` | Rank-selective `nsys profile` wrapper for MPI launches |
| `manage-sim.sh` | Simulation directory orchestrator: rsync template, patch Slurm headers, submit sweeps |

---

## nsys-mpi-wrapper { #nsys-mpi-wrapper }

Runs `nsys profile` on selected MPI ranks only (default: rank 0). All other
ranks execute the application directly. Use as an `srun` wrapper.

### Usage

```bash
# Profile only rank 0 (default)
srun --ntasks=8 scripts/common/nsys-mpi-wrapper.sh ./my_app [args...]

# Profile ranks 0 and 1
NSYS_RANKS="0 1" srun --ntasks=8 scripts/common/nsys-mpi-wrapper.sh ./my_app

# Custom output dir and extra flags (e.g. Roihu GH200 GPU metrics)
NSYS_OUT_DIR=/scratch/profiles \
NSYS_TRACE="cuda,mpi,nvtx,osrt" \
NSYS_EXTRA="--gpu-metrics-set=gh100 --nic-metrics=true" \
srun nsys-mpi-wrapper.sh ./my_app
```

### Environment variables

| Variable | Default | Description |
|---|---|---|
| `NSYS_OUT_DIR` | `.` | Output directory for `.nsys-rep` files and per-rank stdout |
| `NSYS_RANKS` | `0` | Space-separated list of ranks to profile |
| `NSYS_TRACE` | `cuda,mpi,nvtx,osrt` | Comma-separated nsys trace flags |
| `NSYS_EXTRA` | _(empty)_ | Extra flags passed verbatim to `nsys profile` |

### Script

```bash title="scripts/common/nsys-mpi-wrapper.sh" linenums="1"
--8<-- "scripts/common/nsys-mpi-wrapper.sh"
```

---

## manage-sim { #manage-sim }

Simulation directory orchestrator for suN_gauge_twist / suN_gauge_twist (muca) sweeps.
Designed for use with the LUMI and Mahti batch scripts.

### What it does

1. `rsync`s a template directory to a target run directory (excluding output/config/weight data)
2. Patches the `parameters` file for the correct lattice volume
3. Optionally patches Slurm headers in `batch-files/*.sh` via env vars
4. Calls `generate_muca_params.sh` for each beta point
5. Submits one `sbatch` job per beta/SU_N combination

### Usage

```bash
# Submit a sweep of beta values for SU(8) on a 20x20x40x6 lattice
./manage_sim.sh 8 "20,20,40,6" /scratch/my_run_dir batch-files/batch-lumi.sh \
    "1.85 5000 0.5 0.001" \
    "1.90 5000 0.5 0.001" \
    "1.95 5000 0.5 0.001"

# Override Slurm settings for a test run
SLURM_PARTITION=dev-g SLURM_TIME=1:00:00 \
    ./manage_sim.sh 8 "10,10,20,6" /scratch/test_dir batch-files/batch-lumi.sh "1.85 100"
```

### Script

```bash title="scripts/common/manage-sim.sh" linenums="1"
--8<-- "scripts/common/manage-sim.sh"
```
