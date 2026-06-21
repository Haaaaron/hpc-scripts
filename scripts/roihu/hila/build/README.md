# Multi-backend build system — suN_gauge / hila_healthcheck

Builds all six GPU communication backend variants from a single invocation.
The six variants are:

| Variant | Compile flags | Backend |
| :-- | :-- | :-- |
| `vanilla` | (none) | Plain MPI + GPU-aware comm |
| `overlap` | `GPU_OVERLAP_COMM=1` | MPI + compute/comm overlap |
| `ccl` | `GPU_CCL=1` | NCCL/RCCL |
| `ccl_overlap` | `GPU_CCL=1 GPU_OVERLAP_COMM=1` | NCCL + overlap |
| `shmem` | `GPU_SHMEM=1` | NVSHMEM |
| `shmem_overlap` | `GPU_SHMEM=1 GPU_OVERLAP_COMM=1` | NVSHMEM + overlap |

## Files

| File | Purpose |
| :-- | :-- |
| `Makefile.test.suN_gauge` | Build all 6 variants of `suN_gauge` |
| `Makefile.test.hila_healthcheck` | Build all 6 variants of `hila_healthcheck` |
| `roihu-gpu.mk` | Architecture file for Roihu GH200 (`sm_90a`, nvcc + cuda/13.1.1 + openmpi/5.0.8) |

`roihu-gpu.mk` is committed to HILA at `libraries/target_arch/roihu-gpu.mk`.
The `Makefile.test.*` files live only here — they are Roihu-specific (absolute
paths to nvhpc, NVSHMEM, HPCX) and are not part of the HILA upstream source.

## Deployment

Copy the Makefile into the application directory on Roihu, then build:

```bash
# suN_gauge — all 6 variants (vanilla + overlap built by default)
cp Makefile.test.suN_gauge HILA/applications/suN_gauge/Makefile.test
cd HILA/applications/suN_gauge
make -f Makefile.test ARCH=roihu-gpu all           # vanilla + overlap
make -f Makefile.test ARCH=roihu-gpu ccl ccl_overlap shmem shmem_overlap
make -f Makefile.test ARCH=roihu-gpu clean

# hila_healthcheck — same pattern
cp Makefile.test.hila_healthcheck HILA/applications/hila_healthcheck/Makefile.test
cd HILA/applications/hila_healthcheck
make -f Makefile.test ARCH=roihu-gpu vanilla overlap ccl ccl_overlap shmem shmem_overlap
```

Binaries land in `build_{variant}/{app}_{variant}`, e.g.
`build_shmem/suN_gauge_shmem`.

## Roihu-specific notes

### Module environment

```bash
module load gcc/15.2.0 openmpi/5.0.8 cuda/13.1.1
```

### NVSHMEM (shmem/shmem_overlap)

NVSHMEM has no standalone Roihu module — it ships bundled inside `nvhpc`.
Loading the `nvhpc` module would swap out `gcc/openmpi`, breaking the other
five variants. The Makefile bypasses this by pointing directly at the bundled
paths:

- `NVSHMEM_DIR = /appl/soft/manual/general/aarch64/nvhpc/Linux_aarch64/26.3/comm_libs/13.1/nvshmem`
- `NVHPC_NVCC = .../nvhpc/.../cuda/13.1/bin/nvcc`
- `NVHPC_MPI_DIR = .../nvhpc/.../hpcx-2.25.1/ompi`

The `shmem*` variants compile and link entirely with `nvhpc`'s bundled nvcc
and HPCX MPI. Mixing with the project's separate `cuda/13.1.1` module hits an
nvlink device-code ABI mismatch ("ABI version '8' is incompatible with target
ABI version '7'", confirmed 2026-06-20).

### NCCL (ccl/ccl_overlap)

Links against system `libnccl` (`-lnccl`), available after loading the normal
cuda module. No extra compiler/linker path needed beyond what `roihu-gpu.mk`
provides.
