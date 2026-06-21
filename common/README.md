# common — Machine-agnostic helpers

Scripts here have no `#SBATCH` headers and no machine-specific paths.
They can be sourced or called from any machine's scripts.

| Script | Purpose |
|---|---|
| `nsys-mpi-wrapper.sh` | Rank-selective nsys profiler wrapper for MPI launches. Use as srun wrapper: `srun nsys-mpi-wrapper.sh ./app`. Configure via `NSYS_OUT_DIR`, `NSYS_RANKS`, `NSYS_TRACE`, `NSYS_EXTRA`. |
