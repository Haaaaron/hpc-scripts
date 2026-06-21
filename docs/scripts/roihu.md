# Roihu Script Database

All scripts available for the Roihu cluster, categorised by project.

??? note "Project: HILA"
    | Script | Description | View |
    | :--- | :--- | :--- |
    | `batch-suN-roihu.sh` | suN_gauge production batch job | [View](#batch-sun-roihush) |
    | `batch-suN-test.sh` | Vanilla vs overlap correctness + timing | [View](#batch-sun-testsh) |
    | `batch-healthcheck.sh` | All-backend healthcheck (vanilla, ccl, shmem) | [View](#batch-healthchecksh) |
    | `debug-ccl.sh` | Minimal single-run job with `NCCL_DEBUG=INFO` | [View](#debug-cclsh) |
    | `debug-shmem.sh` | NVSHMEM full trace run with core dumps | [View](#debug-shmemsh) |
    | `nsys-repro.sh` | nsys isolation reproducer (profiling bug) | [View](#nsys-reprosh) |
    | `manage-sim.sh` | Simulation directory orchestrator for sweeps | [View](#manage-simsh) |

    !!! bug "nsys is broken on Roihu (as of 2026-06)"
        See `nsys-repro.sh` below. Root cause still unknown — tracked in `notes.md`.

    ---

    #### `batch-suN-roihu.sh` { #batch-sun-roihush }
    ??? note "View `batch-suN-roihu.sh`"
        Multi-mode batch script. Set `MODE=` before submitting (`vanilla` [default], `sanitizer`, `gdb`).
        ```bash title="Usage"
        sbatch batch-suN-roihu.sh                     # vanilla
        MODE=gdb HANG_WAIT=120 sbatch batch-suN-roihu.sh  # hang debug
        MODE=sanitizer sbatch batch-suN-roihu.sh      # memory check
        ```
        ```bash title="scripts/roihu/hila/batch-suN-roihu.sh" linenums="1"
        --8<-- "scripts/roihu/hila/batch-suN-roihu.sh"
        ```

    #### `batch-suN-test.sh` { #batch-sun-testsh }
    ??? note "View `batch-suN-test.sh`"
        Runs suN_gauge in `vanilla` and `overlap` builds back-to-back, diffs outputs, reports wall time, and prints a timer table.
        ```bash title="Usage"
        sbatch batch-suN-test.sh
        EXTRA_BINS="ccl=./build_ccl/suN_gauge_ccl" sbatch batch-suN-test.sh
        ```
        ```bash title="scripts/roihu/hila/batch-suN-test.sh" linenums="1"
        --8<-- "scripts/roihu/hila/batch-suN-test.sh"
        ```

    #### `batch-healthcheck.sh` { #batch-healthchecksh }
    ??? note "View `batch-healthcheck.sh`"
        Runs all six hila_healthcheck backends in sequence — `vanilla`, `overlap`, `ccl`, `ccl_overlap`, `shmem`, `shmem_overlap` — each with a 120s timeout.
        ```bash title="scripts/roihu/hila/batch-healthcheck.sh" linenums="1"
        --8<-- "scripts/roihu/hila/batch-healthcheck.sh"
        ```

    #### `debug-ccl.sh` { #debug-cclsh }
    ??? note "View `debug-ccl.sh`"
        Minimal single-run job with `NCCL_DEBUG=INFO` to capture full NCCL initialisation logs. Used when the CCL backend hangs or errors silently.
        ```bash title="scripts/roihu/hila/debug-ccl.sh" linenums="1"
        --8<-- "scripts/roihu/hila/debug-ccl.sh"
        ```

    #### `debug-shmem.sh` { #debug-shmemsh }
    ??? note "View `debug-shmem.sh`"
        Runs `hila_healthcheck_shmem` with maximum NVSHMEM verbosity, synchronous kernel execution, and core dumps enabled.
        ```bash title="scripts/roihu/hila/debug-shmem.sh" linenums="1"
        --8<-- "scripts/roihu/hila/debug-shmem.sh"
        ```

    #### `nsys-repro.sh` { #nsys-reprosh }
    ??? note "View `nsys-repro.sh`"
        Three-step isolation test to determine exactly where nsys breaks on Roihu, independent of the MPI harness.
        ```bash title="scripts/roihu/hila/nsys-repro.sh" linenums="1"
        --8<-- "scripts/roihu/hila/nsys-repro.sh"
        ```

    #### `manage-sim.sh` { #manage-simsh }
    ??? note "View `manage-sim.sh`"
        Simulation directory orchestrator for suN_gauge_twist sweeps. Patches Slurm headers, `rsync`s templates, and calls `generate_muca_params.sh`.
        ```bash title="Usage"
        # Submit a sweep of beta values
        ./manage_sim.sh 8 "20,20,40,6" /scratch/my_run_dir batch-files/batch-lumi.sh "1.85 5000 0.5 0.001"
        ```
        ```bash title="scripts/hila/manage-sim.sh" linenums="1"
        --8<-- "scripts/hila/manage-sim.sh"
        ```

??? note "Project: CCRCB"
    | Script | Description | View |
    | :--- | :--- | :--- |
    | `batch-roihu.sh` | Full suite benchmark runner (timing, NCU, NSYS) | [View](#batch-roihush) |

    ---

    #### `batch-roihu.sh` { #batch-roihush }
    ??? note "View `batch-roihu.sh` (CCRCB)"
        Runs the CCRCB performance benchmarking suite. Supports 3 modes (`1`: plain timing, `2`: NCU profiling, `3`: NSYS profiling).
        ```bash title="Usage"
        sbatch batch-roihu.sh 1  # Run timing benchmarks
        sbatch batch-roihu.sh 2  # Run NCU profiler
        sbatch batch-roihu.sh 3  # Run NSYS profiler and export SQL/CSV
        ```
        ```bash title="scripts/roihu/ccrcb/batch-roihu.sh" linenums="1"
        --8<-- "scripts/roihu/ccrcb/batch-roihu.sh"
        ```
