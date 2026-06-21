# Roihu Script Database

All scripts available for the Roihu cluster, categorised by project.

??? note "Project: HILA"
    **Production / misc**

    | Script | Description | View |
    | :--- | :--- | :--- |
    | `batch-suN-roihu.sh` | suN_gauge production batch job | [View](#batch-sun-roihush) |
    | `nsys-repro.sh` | nsys isolation reproducer (profiling bug) | [View](#nsys-reprosh) |
    | `manage-sim.sh` | Simulation directory orchestrator for sweeps | [View](#manage-simsh) |

    !!! bug "nsys is broken on Roihu (as of 2026-06)"
        See `nsys-repro.sh` below. Root cause still unknown — tracked in `notes.md`.

    ??? note "View `batch-suN-roihu.sh`"
        <a id="batch-sun-roihush"></a>
        Multi-mode batch script. Set `MODE=` before submitting (`vanilla` [default], `sanitizer`, `gdb`).
        ```bash title="Usage"
        sbatch batch-suN-roihu.sh                     # vanilla
        MODE=gdb HANG_WAIT=120 sbatch batch-suN-roihu.sh  # hang debug
        MODE=sanitizer sbatch batch-suN-roihu.sh      # memory check
        ```
        ```bash title="scripts/roihu/hila/batch-suN-roihu.sh" linenums="1"
        --8<-- "scripts/roihu/hila/batch-suN-roihu.sh"
        ```

    ??? note "View `nsys-repro.sh`"
        <a id="nsys-reprosh"></a>
        Three-step isolation test to determine exactly where nsys breaks on Roihu, independent of the MPI harness.
        ```bash title="scripts/roihu/hila/nsys-repro.sh" linenums="1"
        --8<-- "scripts/roihu/hila/nsys-repro.sh"
        ```

    ??? note "View `manage-sim.sh`"
        <a id="manage-simsh"></a>
        Simulation directory orchestrator for suN_gauge_twist sweeps. Patches Slurm headers, `rsync`s templates, and calls `generate_muca_params.sh`.
        ```bash title="Usage"
        # Submit a sweep of beta values
        ./manage_sim.sh 8 "20,20,40,6" /scratch/my_run_dir batch-files/batch-lumi.sh "1.85 5000 0.5 0.001"
        ```
        ```bash title="scripts/hila/manage-sim.sh" linenums="1"
        --8<-- "scripts/hila/manage-sim.sh"
        ```

    ---

    **Multi-backend build** — `build/` (Makefiles for all 6 comm backend variants + Roihu arch file). See that folder's `README.md` for the NVSHMEM/nvhpc path workaround and ABI note.

    | File | Description | View |
    | :--- | :--- | :--- |
    | `Makefile.test.suN_gauge` | Builds all 6 suN_gauge variants (`vanilla` → `shmem_overlap`) | [View](#makefiletestsuN_gauge) |
    | `Makefile.test.hila_healthcheck` | Same for hila_healthcheck | [View](#makefiletesthila_healthcheck) |
    | `roihu-gpu.mk` | HILA arch file for Roihu GH200 (sm_90a, nvcc, cuda/13.1.1) | [View](#roihu-gpumk) |

    ??? note "View `Makefile.test.suN_gauge`"
        <a id="makefiletestsuN_gauge"></a>
        Single-file build system for all 6 suN_gauge comm backend variants. `shmem*` variants use nvhpc's bundled nvcc/HPCX MPI to avoid an nvlink ABI mismatch with the system cuda module. Default target builds `vanilla` + `overlap`; name variants on the command line to build subsets.
        ```bash title="Usage"
        make -f Makefile.test ARCH=roihu-gpu                            # vanilla + overlap
        make -f Makefile.test ARCH=roihu-gpu ccl ccl_overlap shmem shmem_overlap
        make -f Makefile.test ARCH=roihu-gpu clean
        ```
        ```makefile title="scripts/roihu/hila/build/Makefile.test.suN_gauge" linenums="1"
        --8<-- "scripts/roihu/hila/build/Makefile.test.suN_gauge"
        ```

    ??? note "View `Makefile.test.hila_healthcheck`"
        <a id="makefiletesthila_healthcheck"></a>
        Same structure as `Makefile.test.suN_gauge` but for `hila_healthcheck` (`NDIM=3`, `SPECIAL_BOUNDARY_CONDITIONS`).
        ```makefile title="scripts/roihu/hila/build/Makefile.test.hila_healthcheck" linenums="1"
        --8<-- "scripts/roihu/hila/build/Makefile.test.hila_healthcheck"
        ```

    ??? note "View `roihu-gpu.mk`"
        <a id="roihu-gpumk"></a>
        HILA architecture file for Roihu GH200 — committed to `libraries/target_arch/roihu-gpu.mk` in the HILA repo. Stored here as a reference copy.
        ```makefile title="scripts/roihu/hila/build/roihu-gpu.mk" linenums="1"
        --8<-- "scripts/roihu/hila/build/roihu-gpu.mk"
        ```

    ---

    **Communication backend test** — `communication-backend-test/` (MPI / NCCL
    `GPU_CCL` / NVSHMEM `GPU_SHMEM`, overlap + non-overlap). See that folder's
    `README.md` for the full catalog, bugs found/fixed, and verified state
    (all 6 variants pass in suN_gauge + hila_healthcheck, 1-node and 2-node
    over IB; overlap trio bit-identical).

    | Script | Description | View |
    | :--- | :--- | :--- |
    | `batch-suN-test.sh` | suN_gauge vanilla/overlap + `EXTRA_BINS` correctness + timing | [View](#batch-sun-testsh) |
    | `batch-suN-2node-net.sh` | 2-node / 8-GH200 network test (all 6 variants) | [View](#batch-sun-2node-netsh) |
    | `batch-healthcheck.sh` | All-backend hila_healthcheck (6 variants) | [View](#batch-healthchecksh) |
    | `debug-shmem.sh` | NVSHMEM reliability / checkpoint-restore harness | [View](#debug-shmemsh) |
    | `debug-ccl.sh` | Single-run job with `NCCL_DEBUG=INFO` | [View](#debug-cclsh) |
    | `debug-ccl-bt.sh` | gdb-backtrace harness (localize a hang) | [View](#debug-ccl-btsh) |
    | `debug-sanitizer.sh` | `compute-sanitizer` memcheck | [View](#debug-sanitizersh) |
    | `debug-blockgauge.sh` | `block_gauge` step-localization | [View](#debug-blockgaugesh) |

    ??? note "View `batch-suN-test.sh` (comm backend test)"
        <a id="batch-sun-testsh"></a>
        Runs suN_gauge `vanilla` + `overlap` (+ any `EXTRA_BINS="label=path …"`), diffs `MEAS`, reports wall time and a timer table. Overlap trio is bit-identical (same seed); compare vs vanilla within Monte-Carlo error.
        ```bash title="Usage"
        sbatch batch-suN-test.sh
        EXTRA_BINS="ccl=./build_ccl/suN_gauge_ccl shmem=./build_shmem/suN_gauge_shmem" sbatch batch-suN-test.sh
        ```
        ```bash title="scripts/roihu/hila/communication-backend-test/batch-suN-test.sh" linenums="1"
        --8<-- "scripts/roihu/hila/communication-backend-test/batch-suN-test.sh"
        ```

    ??? note "View `batch-suN-2node-net.sh` (comm backend test)"
        <a id="batch-sun-2node-netsh"></a>
        2-node / 8-GH200 network test (gputest MaxNodes=2). All 6 variants cold-start (inter-node neighbour gathers) + `ccl`/`shmem` restore (inter-node `config_read` scatter over IB); checks the overlap trio is bit-identical across nodes.
        ```bash title="scripts/roihu/hila/communication-backend-test/batch-suN-2node-net.sh" linenums="1"
        --8<-- "scripts/roihu/hila/communication-backend-test/batch-suN-2node-net.sh"
        ```

    ??? note "View `batch-healthcheck.sh` (comm backend test)"
        <a id="batch-healthchecksh"></a>
        Runs all six hila_healthcheck backends in sequence — `vanilla`, `overlap`, `ccl`, `ccl_overlap`, `shmem`, `shmem_overlap` — each with a 120s timeout. Includes the blocked-lattice tests that exercise multi-lattice GPU comm.
        ```bash title="scripts/roihu/hila/communication-backend-test/batch-healthcheck.sh" linenums="1"
        --8<-- "scripts/roihu/hila/communication-backend-test/batch-healthcheck.sh"
        ```

    ??? note "View `debug-shmem.sh` (comm backend test)"
        <a id="debug-shmemsh"></a>
        NVSHMEM reliability / diagnostic harness: multi-rep cold-start + checkpoint-restore with an OK/HANG/ERR tally. Reusable template — edit binary/env/lattice.
        ```bash title="scripts/roihu/hila/communication-backend-test/debug-shmem.sh" linenums="1"
        --8<-- "scripts/roihu/hila/communication-backend-test/debug-shmem.sh"
        ```

    ??? note "View `debug-ccl.sh` (comm backend test)"
        <a id="debug-cclsh"></a>
        Minimal single-run job with `NCCL_DEBUG=INFO` to capture full NCCL initialisation logs. Used when the CCL backend hangs or errors silently.
        ```bash title="scripts/roihu/hila/communication-backend-test/debug-ccl.sh" linenums="1"
        --8<-- "scripts/roihu/hila/communication-backend-test/debug-ccl.sh"
        ```

    ??? note "View `debug-ccl-bt.sh` (comm backend test)"
        <a id="debug-ccl-btsh"></a>
        gdb-backtrace harness: launch the binary as a child, sleep past the slow tests, then `gdb -p` dumps all-thread stacks of each rank. Localizes a hang to the exact MPI/NCCL/CUDA call.
        ```bash title="scripts/roihu/hila/communication-backend-test/debug-ccl-bt.sh" linenums="1"
        --8<-- "scripts/roihu/hila/communication-backend-test/debug-ccl-bt.sh"
        ```

    ??? note "View `debug-sanitizer.sh` (comm backend test)"
        <a id="debug-sanitizersh"></a>
        `compute-sanitizer --tool memcheck` harness, with `UCX_TLS=^cuda_*` to silence CUDA-aware-MPI init noise. Caveat: memcheck is ~50× slow and may not reach late tests within 15 min.
        ```bash title="scripts/roihu/hila/communication-backend-test/debug-sanitizer.sh" linenums="1"
        --8<-- "scripts/roihu/hila/communication-backend-test/debug-sanitizer.sh"
        ```

    ??? note "View `debug-blockgauge.sh` (comm backend test)"
        <a id="debug-blockgaugesh"></a>
        Step-localization for `block_gauge_to_current_lattice`: per-rank markers + `gpuDeviceSynchronize()` after each sub-step. Used to prove the blocked-lattice failure was a synchronization race, not an indexing bug.
        ```bash title="scripts/roihu/hila/communication-backend-test/debug-blockgauge.sh" linenums="1"
        --8<-- "scripts/roihu/hila/communication-backend-test/debug-blockgauge.sh"
        ```

    ---

    **Scaling benchmark** — `scaling-benchmark/` (strong + weak scaling across all 6 backends). See that folder's `README.md` for deployment, output format, and first results (4 and 8 GH200, 2026-06-21).

    | Script | Description | View |
    | :--- | :--- | :--- |
    | `submit-bench.sh` | Driver: generates run dirs with `parameters` + `batch.sh` per (type, GPU-count) and submits. | [View](#submit-benchsh) |
    | `parse-bench.py` | Aggregator: reads `BENCH_RESULT:`/`BENCH_TIMER:` lines from completed output files; prints per-trajectory timing tables, scaling efficiency, optional CSV. | [View](#parse-benchpy) |

    ??? note "View `submit-bench.sh` (scaling benchmark)"
        <a id="submit-benchsh"></a>
        Submission driver for strong- and weak-scaling sweeps over all 6 comm backends. Generates one self-contained Slurm `batch.sh` per (type, GPU-count) in `bench/runs/bench_{type}_N{NNN}/`. Must be run on the Roihu login node; binary paths in generated scripts are relative (`../../../build_<variant>/...`).
        ```bash title="Usage"
        bash bench/submit-bench.sh --type both              # strong + weak, default GPU counts
        bash bench/submit-bench.sh --type strong --gpus "4 8 16 32"
        bash bench/submit-bench.sh --dryrun                 # generate only, don't submit
        ```
        ```bash title="scripts/roihu/hila/scaling-benchmark/submit-bench.sh" linenums="1"
        --8<-- "scripts/roihu/hila/scaling-benchmark/submit-bench.sh"
        ```

    ??? note "View `parse-bench.py` (scaling benchmark)"
        <a id="parse-benchpy"></a>
        Post-processing aggregator. Walks `bench/runs/bench_*/bench_output_*.txt`, extracts tagged lines, and prints per-trajectory timing tables, parallel efficiency (strong: relative to smallest GPU count; weak: ideal=1.0), and an optional full timer breakdown.
        ```bash title="Usage"
        python3 bench/parse-bench.py                        # all results, both scaling types
        python3 bench/parse-bench.py --type strong --csv out.csv
        python3 bench/parse-bench.py --breakdown-ngpu 8     # full timer table for 8-GPU runs
        ```
        ```python title="scripts/roihu/hila/scaling-benchmark/parse-bench.py" linenums="1"
        --8<-- "scripts/roihu/hila/scaling-benchmark/parse-bench.py"
        ```

    ---

    **Tuning sweep** — `tuning-sweep/` (OFAT env-var sweep for MPI/NCCL/NVSHMEM).
    One Slurm job per backend; all experiments run sequentially in that job.
    Phase 2 `--combine` tests the two best individual winners together.
    See `tuning-sweep/README.md` for the full experiment catalog and workflow.

    | Script | Description | View |
    | :--- | :--- | :--- |
    | `submit-tune.sh` | Driver: defines experiment lists, generates per-backend run dirs with `parameters` + `batch.sh`, submits. Phase 2 via `--combine EXP1 EXP2`. | [View](#submit-tunesh) |
    | `parse-tune.py` | Aggregator: reads `TUNE_RESULT:`/`TUNE_TIMER:` lines; prints per-backend ranked tables sorted fastest first with `vs_baseline` column. | [View](#parse-tunepy) |

    ??? note "View `submit-tune.sh` (tuning sweep)"
        <a id="submit-tunesh"></a>
        OFAT sweep driver for UCX / NCCL / NVSHMEM env vars. Generates one `bench/tune/tune_{backend}_N{NNN}/batch.sh` per backend; all experiments for that backend run sequentially in a single Slurm job. Experiments are defined as `"NAME|VAR1=VAL1 VAR2=VAL2"` arrays at the top of the script. Phase 2 with `--combine EXP1 EXP2` generates a 4-experiment job (baseline, EXP1, EXP2, combined).
        ```bash title="Usage"
        bash bench/submit-tune.sh                             # all 3 backends
        bash bench/submit-tune.sh --backend nccl --ngpu 8
        bash bench/submit-tune.sh --backend nccl --combine ALGO_Ring GDR_L3
        bash bench/submit-tune.sh --dryrun
        ```
        ```bash title="scripts/roihu/hila/tuning-sweep/submit-tune.sh" linenums="1"
        --8<-- "scripts/roihu/hila/tuning-sweep/submit-tune.sh"
        ```

    ??? note "View `parse-tune.py` (tuning sweep)"
        <a id="parse-tunepy"></a>
        Post-processing aggregator. Walks `bench/tune/tune_*/tune_output_*.txt`, extracts tagged lines, and prints per-backend ranked tables (fastest first) with `vs_baseline` % improvement relative to the baseline experiment.
        ```bash title="Usage"
        python3 bench/parse-tune.py                          # all backends
        python3 bench/parse-tune.py --backend nccl
        python3 bench/parse-tune.py --top 5 --csv tune.csv
        ```
        ```python title="scripts/roihu/hila/tuning-sweep/parse-tune.py" linenums="1"
        --8<-- "scripts/roihu/hila/tuning-sweep/parse-tune.py"
        ```

??? note "Project: CCRCB"
    | Script | Description | View |
    | :--- | :--- | :--- |
    | `batch-roihu.sh` | Full suite benchmark runner (timing, NCU, NSYS) | [View](#batch-roihush) |

    ---

    ??? note "View `batch-roihu.sh` (CCRCB)"
        <a id="batch-roihush"></a>
        Runs the CCRCB performance benchmarking suite. Supports 3 modes (`1`: plain timing, `2`: NCU profiling, `3`: NSYS profiling).
        ```bash title="Usage"
        sbatch batch-roihu.sh 1  # Run timing benchmarks
        sbatch batch-roihu.sh 2  # Run NCU profiler
        sbatch batch-roihu.sh 3  # Run NSYS profiler and export SQL/CSV
        ```
        ```bash title="scripts/roihu/ccrcb/batch-roihu.sh" linenums="1"
        --8<-- "scripts/roihu/ccrcb/batch-roihu.sh"
        ```
