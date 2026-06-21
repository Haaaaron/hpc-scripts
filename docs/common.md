# Common Helpers

Machine-agnostic scripts with no `#SBATCH` headers. Can be used on any cluster.

---

## nsys-mpi-wrapper { #nsys-mpi-wrapper }

**`scripts/common/nsys-mpi-wrapper.sh`**

Runs `nsys profile` on selected MPI ranks only (default: rank 0). All other
ranks execute the application directly. Use as an `srun` wrapper.

### Usage

```bash
# Profile only rank 0 (default)
srun --ntasks=8 scripts/common/nsys-mpi-wrapper.sh ./my_app [args...]

# Profile ranks 0 and 1
NSYS_RANKS="0 1" srun --ntasks=8 scripts/common/nsys-mpi-wrapper.sh ./my_app

# Custom output dir and extra nsys flags
NSYS_OUT_DIR=/scratch/profiles \
NSYS_TRACE="cuda,mpi,nvtx,osrt" \
NSYS_EXTRA="--gpu-metrics-set=gh100 --nic-metrics=true" \
srun nsys-mpi-wrapper.sh ./my_app
```

### Environment variables

| Variable | Default | Description |
|---|---|---|
| `NSYS_OUT_DIR` | `.` (current dir) | Output directory for `.nsys-rep` files and per-rank stdout |
| `NSYS_RANKS` | `0` | Space-separated list of ranks to profile |
| `NSYS_TRACE` | `cuda,mpi,nvtx,osrt` | Comma-separated nsys trace flags |
| `NSYS_EXTRA` | _(empty)_ | Extra flags passed verbatim to `nsys profile` |

### Script

```bash title="scripts/common/nsys-mpi-wrapper.sh" linenums="1"
--8<-- "scripts/common/nsys-mpi-wrapper.sh"
```
