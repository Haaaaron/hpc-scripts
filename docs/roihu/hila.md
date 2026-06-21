# Roihu — HILA

Scripts for HILA (suN_gauge and related applications) on Roihu.

---

## nsys rank-0 MPI wrapper

Wraps `nsys profile` around MPI rank 0 only; all other ranks run the
application directly. Use as an `srun` wrapper in a batch script.

See [`common/nsys-mpi-wrapper.sh`](../common.md#nsys-mpi-wrapper) for the
machine-agnostic version. Add any Roihu-specific flags (e.g.
`--gpu-metrics-set=gh100`, `--nic-metrics=true`) here.

!!! info "No scripts yet"
    Drop `.sh` files into `scripts/roihu/hila/` and embed them here.
    See the [Adding a script](../index.md#adding-a-script) guide.

---

## nsys reproducer { #nsys-reproducer }

!!! bug "nsys is broken on Roihu (as of 2026-06)"
    Three-step isolation test to pinpoint exactly where nsys fails.
    Add `scripts/roihu/hila/nsys-repro.sh` and embed it here once migrated.
