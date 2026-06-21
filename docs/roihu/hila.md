# Roihu — HILA

Scripts for HILA (suN_gauge and related applications) on Roihu (GH200).

!!! bug "nsys is broken on Roihu (as of 2026-06)"
    See [nsys-repro.sh](#nsys-repro) for the isolation reproducer.
    Root cause still unknown — tracked in `notes.md`.

---

## batch-suN-roihu.sh — suN_gauge production batch job { #batch-suN-roihu }

Multi-mode batch script. Set `MODE=` before submitting:

| `MODE` | What it does |
|---|---|
| `vanilla` (default) | Plain run, `CUDA_VISIBLE_DEVICES` set per rank |
| `sanitizer` | Wraps with `compute-sanitizer --tool memcheck` |
| `gdb` | Runs normally for `HANG_WAIT` seconds; if still alive, attaches `cuda-gdb` to every rank and dumps backtraces, then cancels the job |

```bash title="Usage"
sbatch batch-suN-roihu.sh                     # vanilla
MODE=gdb HANG_WAIT=120 sbatch batch-suN-roihu.sh  # hang debug
MODE=sanitizer sbatch batch-suN-roihu.sh      # memory check
```

```bash title="scripts/roihu/hila/batch-suN-roihu.sh" linenums="1"
--8<-- "scripts/roihu/hila/batch-suN-roihu.sh"
```

---

## batch-suN-test.sh — vanilla vs overlap correctness + timing { #batch-suN-test }

Runs suN_gauge in `vanilla` and `overlap` builds back-to-back, then:

- Diffs every `MEAS` output line between the two (relative tolerance `1e-10`)
- Reports per-trajectory wall time (avg/min/max) for each binary
- Prints a timer table (Updates, MPI send/wait, etc.) side-by-side
- Supports additional binaries via `EXTRA_BINS="ccl=./build_ccl/suN_gauge_ccl"`
- Handles optional nsys profiling if `NSYS_BIN` is set

```bash title="Usage"
sbatch batch-suN-test.sh
EXTRA_BINS="ccl=./build_ccl/suN_gauge_ccl" sbatch batch-suN-test.sh
```

```bash title="scripts/roihu/hila/batch-suN-test.sh" linenums="1"
--8<-- "scripts/roihu/hila/batch-suN-test.sh"
```

---

## batch-healthcheck.sh — all-backend healthcheck { #batch-healthcheck }

Runs all six hila_healthcheck backends in sequence — `vanilla`, `overlap`,
`ccl`, `ccl_overlap`, `shmem`, `shmem_overlap` — each with a 120s timeout.
Generates per-run wrap scripts that bake in the correct `LD_LIBRARY_PATH`
(shmem backends need the HPCX OMPI dir, not system OpenMPI).

```bash title="scripts/roihu/hila/batch-healthcheck.sh" linenums="1"
--8<-- "scripts/roihu/hila/batch-healthcheck.sh"
```

---

## debug-ccl.sh — NCCL_DEBUG=INFO isolated run { #debug-ccl }

Minimal single-run job with `NCCL_DEBUG=INFO` to capture full NCCL
initialisation logs. Used when the CCL backend hangs or errors silently.

```bash title="scripts/roihu/hila/debug-ccl.sh" linenums="1"
--8<-- "scripts/roihu/hila/debug-ccl.sh"
```

---

## debug-shmem.sh — NVSHMEM full trace run { #debug-shmem }

Runs `hila_healthcheck_shmem` with:

- `NVSHMEM_DEBUG=TRACE` + `NVSHMEM_DEBUG_SUBSYS=ALL` — maximum NVSHMEM verbosity
- `CUDA_LAUNCH_BLOCKING=1` — forces synchronous kernel execution so async GPU faults surface at the actual failing call
- `ulimit -c unlimited` — enables core dumps
- 60s timeout via `timeout`

```bash title="scripts/roihu/hila/debug-shmem.sh" linenums="1"
--8<-- "scripts/roihu/hila/debug-shmem.sh"
```

---

## nsys-repro.sh — nsys isolation reproducer { #nsys-repro }

Three-step isolation test to determine exactly where nsys breaks on Roihu,
independent of the MPI harness:

1. `nsys profile` on a plain CPU `sleep` (no GPU/CUDA at all)
2. `nsys launch` + `start`/`stop` two-phase workflow on the same
3. `nsys profile` on `nvidia-smi` (NVML, no CUDA context)

```bash title="scripts/roihu/hila/nsys-repro.sh" linenums="1"
--8<-- "scripts/roihu/hila/nsys-repro.sh"
```
