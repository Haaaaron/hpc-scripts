# hpc-scripts

Centralized catalog of HPC test, profiling, and benchmarking scripts — the
scripts that don't belong inside any individual project repo but keep getting
needed and lost.

## Philosophy

- **Machine-first layout** — one top-level directory per cluster. When you're
  SSH'd into Roihu you `cd ~/hpc-scripts/roihu/` and everything for that machine
  is right there.
- **Self-contained scripts** — each script carries its own `#SBATCH` headers.
  No external tooling needed to submit; just `sbatch script.sh`.
- **Deployed via git** — clone once per cluster (`git clone <remote> ~/hpc-scripts`),
  update with `git pull`. No mutagen sync involved.

## Layout

```
hpc-scripts/
├── README.md           # this file
├── machines.md         # machine dictionary (hardware, modules, quirks)
│
├── roihu/              # CSC Roihu — GH200 cluster
│   ├── README.md
│   ├── common/         # not tied to any project
│   ├── hila/
│   ├── ccrcb/
│   └── nvshmem/
│
├── thea/               # Thea cluster
│   ├── README.md
│   ├── common/
│   ├── ccrcb/
│   └── nvshmem/
│
├── mahti/              # CSC Mahti — A100 cluster
│   ├── README.md
│   ├── common/
│   └── hila/
│
├── lumi/               # LUMI — AMD MI250X cluster
│   ├── README.md
│   ├── common/
│   └── hila/
│
└── common/             # machine-agnostic helpers (no #SBATCH headers)
```

## Adding a script

1. Put it under `<machine>/<project>/` (or `<machine>/common/` if not project-specific).
2. Give it a descriptive name: `nsys-rank0-wrapper.sh`, `batch-hila-test.sh`, etc.
3. Add a comment block at the top describing what it does, which job it was
   originally written for, and any dependencies or gotchas.
4. Commit and push so it's not lost.

## See also

- `machines.md` — hardware specs, module load commands, Slurm partitions, known issues
- Per-machine `README.md` files for environment setup notes
