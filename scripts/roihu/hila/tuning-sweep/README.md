# Env-var tuning sweep — suN_gauge

Systematically sweeps UCX / NCCL / NVSHMEM environment variables to find the
optimal transport configuration for each of the three comm backends on Roihu
(GH200):

| Backend group | Slurm binary | Vars targeted |
| :-- | :-- | :-- |
| `mpi` | `vanilla` | UCX transport, rendezvous, RDMA, HCOLL |
| `nccl` | `ccl` | NCCL algorithm, protocol, GDR, channels |
| `shmem` | `shmem` | NVSHMEM heap/transport, UCX under NVSHMEM |

Only the non-overlap variant is swept (findings apply equally to `*_overlap`).

## Deployment

Deploy inside the HILA app dir — same location as `submit_bench.sh`:

```
HILA/applications/suN_gauge/bench/
├── submit-tune.sh     ← copy here
├── parse-tune.py      ← copy here
└── tune/              ← created on first run
    ├── tune_nccl_N008/
    │   ├── parameters
    │   ├── batch.sh
    │   ├── output/
    │   └── tune_output_<jobid>.txt
    └── ...
```

Set `ACCOUNT=` in the script before deploying to Roihu.

## Workflow

### Phase 1 — OFAT sweep

Run from the Roihu login node (needs `sbatch`):

```bash
cd HILA/applications/suN_gauge

# All three backends in one go (3 jobs submitted):
bash bench/submit-tune.sh

# Single backend, custom GPU count:
bash bench/submit-tune.sh --backend nccl --ngpu 8

# Preview generated dirs without submitting:
bash bench/submit-tune.sh --dryrun
```

After jobs complete (results mutagen-synced to local):

```bash
python3 bench/parse-tune.py                          # all backends
python3 bench/parse-tune.py --backend nccl           # one backend
python3 bench/parse-tune.py --top 5                  # top 5 per backend
python3 bench/parse-tune.py --csv tune_results.csv   # CSV export
```

Output is sorted fastest → slowest with `vs_baseline` column showing % improvement.
See `examples/` for reference output from the 2026-06-21 Roihu runs.

### Phase 2 — combine best individual winners

After identifying the top-2 experiments, run a 4-entry combination job:

```bash
bash bench/submit-tune.sh --backend nccl --combine ALGO_Ring GDR_L3
```

This generates `tune_nccl_N008_phase2/` and tests: baseline, ALGO_Ring alone,
GDR_L3 alone, and ALGO_Ring+GDR_L3 combined.

### Bake the winner into production

Once the optimal config is identified, add the winning `export VAR=VAL` lines
to the `make_wrap()` `case "*ccl*")` / `case "*shmem*")` branches in
`bench/submit_bench.sh` (and the production `batch-suN-roihu.sh`).

## Results (Roihu, 2026-06-21, 8 GH200, 128×128×128×64)

**Conclusion: defaults are already optimal on Roihu GH200. No env-var tuning needed.**

All three backends are completely flat across their experiment sets:

| Backend | Baseline (s/traj) | Range across all exps | Notable outliers |
| :-- | --: | :-- | :-- |
| mpi (vanilla) | 0.803 | ±0.03% (excl. outliers) | `UCX_TLS_rc*` crash (rc=124/143); `UCX_RNDV_inf` +262% (MPI_wait 35s vs 2.4s); `UCX_NET_DEV` +11.9% |
| nccl (ccl) | 0.823 | ±0.3% | None — all 14 experiments within noise |
| shmem (shmem) | 0.759 | ±0.25% | None — all 9 experiments within noise |

Raw tagged output in `examples/`. Parse locally with `parse-tune.py --tune-dir examples/`.

**Why UCX_RNDV_inf is so bad for MPI**: `RNDV_THRESH=inf` forces all transfers into
eager protocol — fine for small messages but suN_gauge's halocopy buffers exceed the
eager limit, so UCX falls back to a slow path. The default threshold (auto) correctly
uses RDMA rendezvous for those sizes.

**Why UCX_TLS_rc* crash**: Roihu uses `rc_verbs` by default which includes CUDA-aware
RDMA. Forcing `UCX_TLS=rc,sm,self` or `rc:cuda_ipc` removes the CUDA transport and
breaks GPU-Direct; UCX exits with a transport error.

Phase 2 (combine) was not pursued as no individual winners were found.

## Curated experiment list

### MPI (`vanilla` binary — UCX / OpenMPI)

| Experiment | Env var(s) | Rationale |
| :-- | :-- | :-- |
| `baseline` | — | Current default |
| `UCX_TLS_rc` | `UCX_TLS=rc,sm,self` | Force reliable connection IB |
| `UCX_TLS_rc_cuipc` | `UCX_TLS=rc:cuda_ipc,sm,self` | RC + intra-node GPU IPC |
| `UCX_NET_DEV` | `UCX_NET_DEVICES=mlx5_0:1` | Explicit HCA selection (CCRCB uses this) |
| `UCX_RNDV_0` | `UCX_RNDV_THRESH=0` | All RDMA rendezvous |
| `UCX_RNDV_inf` | `UCX_RNDV_THRESH=inf` | All eager (tested safe in debug runs) |
| `UCX_RNDV_4k` | `UCX_RNDV_THRESH=4096` | Rendezvous threshold tuning |
| `UCX_GDRDMA` | `UCX_IB_GPU_DIRECT_RDMA=yes` | Force GPU-Direct RDMA (CCRCB uses this) |
| `UCX_EAGER2` | `UCX_MAX_EAGER_RAILS=2` | Multi-rail eager sends |
| `CUDA_MAXCONN` | `CUDA_DEVICE_MAX_CONNECTIONS=32` | More hardware comm contexts |
| `HCOLL` | `OMPI_MCA_coll_hcoll_enable=1` | HCOLL collectives |

### NCCL (`ccl` binary)

| Experiment | Env var(s) | Rationale |
| :-- | :-- | :-- |
| `baseline` | — | Current default |
| `ALGO_Ring` | `NCCL_ALGO=Ring` | Force ring algorithm |
| `ALGO_Tree` | `NCCL_ALGO=Tree` | Force tree (better for large messages) |
| `PROTO_LL` | `NCCL_PROTO=LL` | Low-latency protocol (small messages) |
| `PROTO_LL128` | `NCCL_PROTO=LL128` | 128-byte LL variant |
| `PROTO_Simple` | `NCCL_PROTO=Simple` | Simple protocol (CCRCB default) |
| `GDR_L3` | `NCCL_NET_GDR_LEVEL=3` | GDR level = PHB (CCRCB uses this) |
| `GDR_READ` | `NCCL_NET_GDR_READ=1` | Enable GDR reads |
| `DMABUF` | `NCCL_DMABUF_ENABLE=1` | DMA-buf transfers (CCRCB uses this) |
| `CROSS_NIC` | `NCCL_CROSS_NIC=1` | Allow cross-NIC routing (CCRCB uses this) |
| `CH4` | `NCCL_MIN_NCHANNELS=4` | Minimum 4 channels |
| `CH8` | `NCCL_MIN_NCHANNELS=8` | Minimum 8 channels |
| `FLUSH_DIS` | `NCCL_GDR_COPY_FLUSH_DISABLE=1` | Disable GDR flush (CCRCB uses this) |
| `CCRCB_SET` | all of the above 5 CCRCB vars together | Full CCRCB tuning set |

### NVSHMEM (`shmem` binary)

| Experiment | Env var(s) | Rationale |
| :-- | :-- | :-- |
| `baseline` | — | Current default (OPAL_PREFIX + SYM=2G) |
| `IBRC` | `NVSHMEM_REMOTE_TRANSPORT=ibrc` | Explicit ibrc transport (CCRCB uses this) |
| `NO_VMM` | `NVSHMEM_DISABLE_CUDA_VMM=1` | Disable CUDA VMM (may reduce overhead) |
| `SYM_1G` | `NVSHMEM_SYMMETRIC_SIZE=1G` | Smaller heap (overrides 2G default) |
| `SYM_4G` | `NVSHMEM_SYMMETRIC_SIZE=4G` | Larger heap |
| `UCX_TLS_rc` | `UCX_TLS=rc,sm,self` | UCX transport layer under NVSHMEM |
| `UCX_GDRDMA` | `UCX_IB_GPU_DIRECT_RDMA=yes` | GPU-Direct RDMA in UCX path |
| `UCX_NET_DEV` | `UCX_NET_DEVICES=mlx5_0:1` | Explicit HCA for UCX |
| `CCRCB_SET` | IBRC + UCX_NET_DEV + UCX_GDRDMA | Full CCRCB shmem tuning set |

## Output format

```
TUNE_META:   backend=nccl ngpu=8 lattice=128x128x128x64 traj=20 exp_count=14
TUNE_RESULT: backend=nccl ngpu=8 lattice=128x128x128x64 exp=ALGO_Ring label=ccl per_traj_s=0.782 rc=0
TUNE_TIMER:  backend=nccl ngpu=8 exp=ALGO_Ring timer=Updates      total_s=14.2
TUNE_TIMER:  backend=nccl ngpu=8 exp=ALGO_Ring timer=Staplesum    total_s=27.4
TUNE_TIMER:  backend=nccl ngpu=8 exp=ALGO_Ring timer=MPI_wait_rcv total_s=1.9
TUNE_TIMER:  backend=nccl ngpu=8 exp=ALGO_Ring timer=MPI_post_rcv total_s=0.8
```

## Timing budget (gputest, 15 min)

| Backend | Experiments | Est. time |
| :-- | --: | :-- |
| mpi (11 exp) | 11 × (20×0.8s + 30s) | ~5 min |
| nccl (14 exp) | 14 × (20×0.8s + 30s) | ~6 min |
| shmem (9 exp) | 9 × (20×0.8s + 30s) | ~4 min |

All three fit in separate 15-min gputest jobs. 3 jobs total for a full Phase 1.

## Roihu gotchas

- `#SBATCH --export=ALL,CSC_ENV_INIT_NON_INTERACTIVE=yes` required for
  `module load` in batch jobs.
- `shmem` uses HPCX MPI; its wrapper prepends `$HPCX_OMPI_DIR/lib` and sets
  `OPAL_PREFIX`. The tune_env for shmem experiments is injected AFTER this block,
  so `SYM_1G` (`NVSHMEM_SYMMETRIC_SIZE=1G`) correctly overrides the 2G default
  (last `export` wins in bash).
- `submit-tune.sh` must run on the Roihu login node; binary paths in generated
  `batch.sh` are relative (`../../../build_<variant>/...`).
- `AssocMaxSubmitJobLimit` caps total submitted jobs at ~22. If at capacity,
  wait for production jobs to finish before submitting tuning jobs.
