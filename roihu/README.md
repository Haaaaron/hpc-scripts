# Roihu Scripts

CSC Roihu cluster — GH200 (Grace Hopper) nodes.
See `../../machines.md` for hardware specs, module loads, and known issues.

## Directory layout

```
roihu/
├── common/     # not tied to any project (healthchecks, env setup, generic wrappers)
├── hila/       # HILA suN_gauge and related applications
├── ccrcb/      # CCRCB SM/interconnect contention benchmarks
└── nvshmem/    # NVSHMEM micro-benchmarks / test kernels
```

## Typical setup on Roihu

```bash
cd ~/hpc-scripts
git pull
# scripts are self-contained — just sbatch or bash directly
sbatch roihu/hila/batch-hila-test.sh
```

## Notes

- Account: `project_2017849`
- `nsys` is broken as of 2026-06; see `hila/nsys-repro.sh` for the reproducer.
