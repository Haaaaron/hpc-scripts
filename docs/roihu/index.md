# Roihu — GH200

CSC Roihu cluster. See [Machines](../machines.md#roihu-csc-gh200-cluster) for
hardware specs, module loads, partitions, and known issues.

## Projects

| Page | Contents |
|---|---|
| [HILA](hila.md) | suN_gauge batch jobs, nsys profiling, CCL/SHMEM debug |
| [CCRCB](ccrcb.md) | SM/interconnect contention benchmarks |
| [NVSHMEM](nvshmem.md) | NVSHMEM micro-benchmarks and test kernels |
| [Common](common.md) | Machine-level scripts not tied to a project |

## Quick setup on Roihu

```bash
git clone https://github.com/your-username/hpc-scripts.git ~/hpc-scripts
```

!!! warning "Known issue"
    `nsys` does not work on Roihu as of 2026-06. See [HILA → nsys reproducer](hila.md#nsys-reproducer).
