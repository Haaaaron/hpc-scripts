# LUMI Script Database

All scripts available for the LUMI cluster (AMD MI250X, 8 GCDs/node), categorised by project.

| Project | Script | Description | View |
| :--- | :--- | :--- | :--- |
| **HILA** | `batch-suN-twist-lumi.sh` | suN_gauge_twist production run | [View](#batch-sun-twist-lumish) |
| **HILA** | `batch-suN-muca-lumi.sh` | suN_gauge_twist multicanonical run | [View](#batch-sun-muca-lumish) |

!!! tip "GPU selection & GPU-aware MPI"
    LUMI uses `ROCR_VISIBLE_DEVICES`. Both scripts generate a per-job `select_gpu` wrapper that sets this from `$SLURM_LOCALID`. Both scripts also set `MPICH_GPU_SUPPORT_ENABLED=1` and load `cray-mpich`.

---

## Script Details

#### `batch-suN-twist-lumi.sh` { #batch-sun-twist-lumish }
??? note "View `batch-suN-twist-lumi.sh`"
    Parameterised via positional args. Defaults to running on `/flash` (fast NVMe) and migrating to `/scratch` on completion.
    ```bash title="Usage"
    sbatch batch-suN-twist-lumi.sh 1.85 1 8,8,8,8 argument flash
    ```
    ```bash title="scripts/lumi/hila/batch-suN-twist-lumi.sh" linenums="1"
    --8<-- "scripts/lumi/hila/batch-suN-twist-lumi.sh"
    ```

#### `batch-suN-muca-lumi.sh` { #batch-sun-muca-lumish }
??? note "View `batch-suN-muca-lumi.sh`"
    MUCA (multicanonical) variant. Uses a config file and generates a per-job `select_gpu` wrapper in `./tmp/`. Flash→scratch migration is included.
    ```bash title="Usage"
    sbatch batch-suN-muca-lumi.sh 1.85 8 10 10 20 6 flash
    ```
    ```bash title="scripts/lumi/hila/batch-suN-muca-lumi.sh" linenums="1"
    --8<-- "scripts/lumi/hila/batch-suN-muca-lumi.sh"
    ```
