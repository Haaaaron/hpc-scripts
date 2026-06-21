# LUMI Scripts

EuroHPC/CSC LUMI cluster — AMD MI250X nodes.
See `../../machines.md` for hardware specs and known issues.

## Directory layout

```
lumi/
├── common/     # not tied to any project
└── hila/       # HILA submit scripts
```

## Notes

- Remember `MPICH_GPU_SUPPORT_ENABLED=1` for GPU-aware MPI.
- Use `module load rocm` rather than system ROCm.
