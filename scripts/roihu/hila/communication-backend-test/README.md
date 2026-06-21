# Communication backend test

SLURM test/diagnostic scripts for HILA's GPU communication backends on Roihu
(GH200). They validate that every backend works, in both overlap and
non-overlap mode, single-node and over the network:

- **MPI** — `vanilla`, `overlap`
- **NCCL** (`GPU_CCL`) — `ccl`, `ccl_overlap`
- **NVSHMEM** (`GPU_SHMEM`) — `shmem`, `shmem_overlap`

`*_overlap` = `GPU_OVERLAP_COMM`. Built per-app via
`make -f Makefile.test ARCH=roihu-gpu <variant>` in
`HILA/applications/{suN_gauge,hila_healthcheck}/`.

Scripts carry their own `#SBATCH` headers (set `--account=<project>` first) and
run from the HILA application dir they target (`./build_<variant>/...`,
`./parameters`, `./config`). Copy into that app dir, then `sbatch`.

## Scripts

| script | app | what it does |
| :-- | :-- | :-- |
| `batch-suN-test.sh` | suN_gauge | runs `vanilla`+`overlap`+`EXTRA_BINS="label=path …"`, extracts `MEAS`, compares. Overlap trio is bit-identical (same seed); compare vs vanilla within MC error. |
| `batch-suN-2node-net.sh` | suN_gauge | **2-node / 8-GH200** network test (gputest MaxNodes=2): all 6 variants cold-start (inter-node neighbour gathers) + `ccl`/`shmem` restore (inter-node `config_read` scatter over IB); checks overlap trio bit-identical across nodes. |
| `batch-healthcheck.sh` | hila_healthcheck | all 6 variants through the full self-test suite (incl. blocked-lattice tests); prints per-variant `***` FAILs + exit codes. |
| `debug-shmem.sh` | suN_gauge | NVSHMEM reliability/diagnostic harness (multi-rep cold + checkpoint-restore, OK/HANG/ERR tally). Reusable template. |
| `debug-ccl.sh` | hila_healthcheck | single-binary NCCL diagnostic (`NCCL_DEBUG=INFO`). |
| `debug-ccl-bt.sh` | hila_healthcheck | gdb-backtrace harness — launch as child, sleep, `gdb -p` all-thread stacks per rank. Localizes a hang to the exact MPI/NCCL/CUDA call. |
| `debug-sanitizer.sh` | hila_healthcheck | `compute-sanitizer --tool memcheck` (with `UCX_TLS=^cuda_*` to silence CUDA-aware-MPI init noise). Caveat: ~50× slow, may not reach late tests in 15 min. |
| `debug-blockgauge.sh` | hila_healthcheck | step-localization for `block_gauge_to_current_lattice`: per-rank markers + `gpuDeviceSynchronize()` after each sub-step. Proved the blocked-lattice bug was a sync race, not indexing. |
| `build-all-backends.sh` | suN_gauge | builds all 6 variants into `build/suN_gauge_<name>` on a login node — drives the plain `make ARCH=roihu-gpu` with per-backend `APP_OPTS`; `roihu-gpu.mk` auto-selects the toolchain (`-lnccl` for ccl; nvhpc nvcc + HPCX MPI + NVSHMEM for shmem). |
| `run-backend-comparison.sh` | suN_gauge | runs all 6 `build/suN_gauge_<name>` on an identical cold-start workload, extracts HILA timers → `timings.csv` + comparison table (+ bar chart if matplotlib present). |
| `plot-comparison.py` | suN_gauge | grouped bar chart (wall / updates-per-traj / staplesum-per-call) from a `run-backend-comparison.sh` `timings.csv`. |

> The last three use the flat `build/suN_gauge_<name>` layout and the committed
> `roihu-gpu.mk` auto-toolchain (`make ARCH=roihu-gpu`), an alternative to the
> per-variant `Makefile.test` + `build_<variant>/` flow the test scripts above use.

## Bugs these found/fixed (HILA branch `lumi-po`, 2026-06-21)

1. GPU_SHMEM bootstrap: `attr.mpi_comm` needs `&`, set CUDA device before
   `nvshmemx_init_attr` (`hila_gpu.cpp`, `b077dfe3`).
2. GPU_CCL blocked-lattice `cudaMemcpyToSymbol`: re-assert device in
   `set_device_globals` (`hila_gpu.cpp`, `5b51c95d`).
3. CCL/SHMEM overlap lost `mark_gather_started` (`field_comm.h`, `0e0c8f87`).
4. shmem collective-alloc deadlock: `start_gather` guard missed `GPU_SHMEM`;
   `gpuDeviceSynchronize` before the collective `nvshmem_malloc`
   (`field_comm.h` + `memory_pool.cpp`, `83324ea0`).
5. blocked-lattice GaugeField-blocking race: device syncs around the async
   cross-lattice buffer hand-off (`gaugefield.h`, `bb90ea4c`).

## Verified (2026-06-21, Roihu 4× and 8× GH200)

- suN_gauge: all 6 variants run; overlap trio bit-identical 1-node **and**
  2-node over IB.
- hila_healthcheck: all 6 variants exit 0 (incl. blocked-lattice tests).
- The `***` FAILs in hila_healthcheck are a pre-existing baseline (`vanilla`
  has them too: reductions / binned-FFT norm / 4×4 Hermitian eigenvalue) —
  comm-backend-unrelated, still to be investigated separately.

## Roihu gotchas

- gputest: MaxNodes=2, MaxTime=15:00.
- Batch jobs need `#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes` for
  `module load` to work non-interactively.
- `shmem`/`shmem_overlap` link nvhpc's bundled HPCX MPI; their launch wrapper
  prepends `$HPCX_OMPI_DIR/lib`, sets `OPAL_PREFIX`, and
  `NVSHMEM_SYMMETRIC_SIZE=2G` (16G starves UCX's rendezvous pool on the large
  lattice).
