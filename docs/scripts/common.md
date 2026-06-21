# Common Scripts Database

Machine-agnostic scripts with no `#SBATCH` headers. Can be used on any cluster.

| Script | Description | View |
| :--- | :--- | :--- |
| `nsys-mpi-wrapper.sh` | Rank-selective `nsys profile` wrapper for MPI launches | [View](#nsys-mpi-wrappersh) |

---

## Script Details

#### `nsys-mpi-wrapper.sh` { #nsys-mpi-wrappersh }
??? note "View `nsys-mpi-wrapper.sh`"
    Runs `nsys profile` on selected MPI ranks only (default: rank 0). All other ranks execute the application directly. Use as an `srun` wrapper.

    **Environment variables:**

    | Variable | Default | Description |
    |---|---|---|
    | `NSYS_OUT_DIR` | `.` | Output directory for `.nsys-rep` files and per-rank stdout |
    | `NSYS_RANKS` | `0` | Space-separated list of ranks to profile |
    | `NSYS_TRACE` | `cuda,mpi,nvtx,osrt` | Comma-separated nsys trace flags |
    | `NSYS_EXTRA` | _(empty)_ | Extra flags passed verbatim to `nsys profile` |

    ```bash title="Usage"
    # Profile only rank 0 (default)
    srun --ntasks=8 scripts/common/nsys-mpi-wrapper.sh ./my_app [args...]
    
    # Custom output dir and extra flags (e.g. Roihu GH200 GPU metrics)
    NSYS_OUT_DIR=/scratch/profiles NSYS_EXTRA="--gpu-metrics-set=gh100" \
    srun nsys-mpi-wrapper.sh ./my_app
    ```

    ```bash title="scripts/common/nsys-mpi-wrapper.sh" linenums="1"
    --8<-- "scripts/common/nsys-mpi-wrapper.sh"
    ```
