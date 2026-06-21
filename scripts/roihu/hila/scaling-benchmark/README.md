# Scaling benchmark — suN_gauge

Strong- and weak-scaling benchmark for all six HILA GPU communication backends
on Roihu (GH200):

- **MPI** — `vanilla`, `overlap`
- **NCCL** (`GPU_CCL`) — `ccl`, `ccl_overlap`
- **NVSHMEM** (`GPU_SHMEM`) — `shmem`, `shmem_overlap`

`*_overlap` = `GPU_OVERLAP_COMM`. All six binaries must be pre-built via
`make -f Makefile.test ARCH=roihu-gpu` in `HILA/applications/suN_gauge/`.

## Scripts

| Script | What it does |
| :-- | :-- |
| `submit-bench.sh` | Driver: generates one run dir per (type, GPU-count), writes `parameters` + a self-contained `batch.sh`, and calls `sbatch`. |
| `parse-bench.py` | Aggregator: reads `BENCH_RESULT:` / `BENCH_TIMER:` lines from all completed output files and prints per-trajectory timing tables, scaling efficiency, and an optional CSV. |

## Deployment

Deploy inside the HILA app dir — the driver derives binary paths relative to
its own location:

```
HILA/applications/suN_gauge/bench/
├── submit-bench.sh     ← this file
├── parse-bench.py      ← this file
└── runs/               ← created on first run
    ├── bench_strong_N004/
    │   ├── parameters
    │   ├── batch.sh
    │   └── bench_output_<jobid>.txt   (after run)
    └── ...
```

Run the driver from the Roihu login node (needs `sbatch`):

```bash
cd HILA/applications/suN_gauge
bash bench/submit-bench.sh --type both           # strong + weak, default GPU counts
bash bench/submit-bench.sh --type strong --gpus "4 8 16 32"
bash bench/submit-bench.sh --dryrun              # generate dirs, don't submit
```

After jobs complete (results mutagen-synced to local):

```bash
python3 bench/parse-bench.py                     # print all tables
python3 bench/parse-bench.py --type strong --csv results.csv
python3 bench/parse-bench.py --breakdown-ngpu 8  # full timer breakdown
```

## Benchmark design

**Strong scaling** — fixed 128×128×128×64 lattice, varying GPU count (default
4→8→16→32→64). All dimensions are divisible by reasonable decomposition factors
up to 64 GPUs. Per-GPU volume at 4 GPUs: ~16.7M sites (~9.6 GB for SU(3)).

**Weak scaling** — fixed 1M sites/GPU (32×32×32×32 base), dimensions expanded
in x→y→z→t→x order so total volume scales exactly with GPU count.

Each run: 50 trajectories, no thermalization, `traj/saved=1000000` (no
checkpoint writes), `beta=8` (production value). Per-binary timeout 600s.
`run_status`/`config` deleted between binaries to force cold starts.

## Partitions

| GPU count | Partition | Time limit |
| :-- | :-- | :-- |
| ≤ 8 (≤ 2 nodes) | `gputest` | 00:15:00 |
| > 8 | `gpumedium` | 01:00:00 |

gputest has 4 nodes (`rg[1101-1102,2101,3101]`), so 2-node jobs fit.

## Output format

The generated `batch.sh` emits tagged lines for easy grepping:

```
BENCH_META:   type=strong ngpu=8 lattice=128x128x128x64 traj=50 beta=8
BENCH_RESULT: type=strong ngpu=8 lattice=128x128x128x64 label=vanilla updates_s=33.8 per_traj_s=0.805 rc=0
BENCH_TIMER:  type=strong ngpu=8 label=vanilla timer=Updates      total_s=33.8
BENCH_TIMER:  type=strong ngpu=8 label=vanilla timer=Staplesum    total_s=30.1
BENCH_TIMER:  type=strong ngpu=8 label=vanilla timer=MPI_wait_rcv total_s=2.1
```

`parse-bench.py` aggregates these into pivot tables (rows=ngpu,
cols=backend) and computes parallel efficiency relative to the smallest
measured GPU count.

## First results (Roihu, 2026-06-21, gputest, 4 and 8 GH200)

Raw tagged output in `examples/`. Parse locally with `parse-bench.py --bench-dir examples/`.


**Strong scaling — 128×128×128×64 fixed lattice**

| Backend | 4 GPU (s/traj) | 8 GPU (s/traj) | Speedup | Efficiency |
| :-- | --: | --: | --: | --: |
| vanilla      | 1.416 | 0.805 | 1.76× | 87.9% |
| overlap      | 1.474 | 0.831 | 1.77× | 88.7% |
| ccl          | 1.418 | 0.825 | 1.72× | 85.9% |
| ccl_overlap  | 1.474 | 0.849 | 1.74× | 86.8% |
| shmem        | 1.407 | 0.757 | 1.86× | **92.9%** |
| shmem_overlap| 1.483 | 0.806 | 1.84× | **91.9%** |

**Weak scaling — 1M sites/GPU (64×64×32×32 → 64×64×64×32)**

| Backend | 4 GPU (s/traj) | 8 GPU (s/traj) | Efficiency |
| :-- | --: | --: | --: |
| vanilla      | 0.0474 | 0.0607 | 78.1% |
| overlap      | 0.0537 | 0.0671 | 80.0% |
| ccl          | 0.0486 | 0.0638 | 76.2% |
| ccl_overlap  | 0.0522 | 0.0673 | 77.6% |
| shmem        | 0.0463 | 0.0576 | **80.4%** |
| shmem_overlap| 0.0536 | 0.0667 | **80.3%** |

Key observations: NVSHMEM (`shmem`) is fastest at both scales and has the best
strong-scaling efficiency (~93%). Overlap variants are ~4–5% slower than
non-overlap at this scale (latency-hiding benefit not yet visible; the
bulk/boundary split overhead dominates at 4–8 GPUs). Weak-scaling efficiency
is lower (~76–80%) than strong scaling (~86–93%) due to higher
surface-to-volume ratio per GPU as one dimension doubles.

## Roihu gotchas

- `#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes` is required for
  `module load` to work in batch jobs (see `agent/HILA.md` for why).
- `shmem`/`shmem_overlap` use nvhpc's bundled HPCX MPI (ABI mismatch with
  system openmpi otherwise); their per-rank wrapper prepends `$HPCX_OMPI_DIR/lib`,
  sets `OPAL_PREFIX`, and `NVSHMEM_SYMMETRIC_SIZE=2G` (16G starves UCX's
  rendezvous pool on the large lattice).
- `submit-bench.sh` must run on the Roihu login node (not locally) since it
  calls `sbatch`. Binary paths in generated `batch.sh` are relative
  (`../../../build_<variant>/...`), so the script is portable across local
  and remote paths.
- `AssocMaxSubmitJobLimit` (default ~22 total jobs) blocks submission when the
  account is at capacity with production runs. Poll and retry.
