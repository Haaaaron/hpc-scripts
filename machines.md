# Machine Dictionary

Reference for every cluster in use. Update when software environments change,
partitions are added/removed, or new quirks are discovered.

---

## Roihu (CSC, GH200 cluster)

| Field | Value |
|---|---|
| Login | `roihu.csc.fi` |
| GPUs | 4× NVIDIA GH200 (Grace Hopper, 96 GB HBM3) per node |
| CPU | ARM Neoverse V2 (Grace), 72 cores per node |
| Interconnect | InfiniBand NDR 400 Gb/s |
| CUDA | 12.x |
| MPI | OpenMPI (CUDA-aware) |
| Slurm partitions | `gputest` (≤15 min, ≤2 nodes), `gpu` |
| Account | `project_2017849` |
| Mutagen sync | Yes — see `agent/HILA.md` for scope |

### Environment (typical module load)

```bash
module load cuda/12.x openmpi/...
```
_(fill in exact module names)_

### Known issues / quirks

- **`nsys` does not work** as of 2026-06 — reproducer in `roihu/hila/nsys-repro.sh`.
  Root cause unknown; tracked in `notes.md`.

---

## Thea

| Field | Value |
|---|---|
| Login | _(fill in)_ |
| GPUs | _(fill in)_ |
| Interconnect | _(fill in)_ |
| CUDA | _(fill in)_ |
| MPI | _(fill in)_ |
| Slurm partitions | _(fill in)_ |
| Account | _(fill in)_ |
| Mutagen sync | No |

### Known issues / quirks

_(none yet)_

---

## Mahti (CSC, A100 cluster)

| Field | Value |
|---|---|
| Login | `mahti.csc.fi` |
| GPUs | 4× NVIDIA A100 (40 GB) per node |
| Interconnect | InfiniBand HDR |
| CUDA | _(fill in)_ |
| MPI | _(fill in)_ |
| Slurm partitions | `gpumedium`, `gputest` |
| Account | `project_2017849` |
| Mutagen sync | No |

### Known issues / quirks

_(none yet)_

---

## LUMI (CSC/EuroHPC, AMD MI250X cluster)

| Field | Value |
|---|---|
| Login | `lumi.csc.fi` |
| GPUs | 8× AMD MI250X (2 GCDs each = 16 logical GPUs) per node |
| Interconnect | Slingshot-11 |
| ROCm | _(fill in)_ |
| MPI | Cray MPICH (GPU-aware) |
| Slurm partitions | `standard-g`, `dev-g` |
| Account | `project_2017849` |
| Mutagen sync | No |

### Known issues / quirks

- MPI GPU-awareness requires `MPICH_GPU_SUPPORT_ENABLED=1`
- Use `rocm` module rather than system ROCm

---

## Local workstation (RTX 3070)

| Field | Value |
|---|---|
| Hostname | _(local)_ |
| GPUs | 1× NVIDIA RTX 3070 (8 GB GDDR6) |
| CUDA | 13.2 |
| MPI | OpenMPI (CUDA-aware, built from source) |
| Scheduler | None — run directly |

### Notes

- Used for local HILA dev/build before pushing to Roihu.
- See `agent/HILA.md` for the local build loop.
