# NVSHMEM Tuning

NVSHMEM provides a PGAS (Partitioned Global Address Space) programming model. Fine-tuning its transport and bootstrap mechanisms is essential for scaling.

## NVSHMEM on Slingshot 11

On Slingshot networks, NVSHMEM relies on `libfabric` and requires careful handling of symmetric memory and the Slurm/PMI bootstrap.

### Essential Variables
```bash
# Force PMI-2 for the internal client library bootstrap
export NVSHMEM_BOOTSTRAP_PMI="PMI-2"
# Crucial for compatibility with CXI
export FI_CXI_OPTIMIZED_MRS="false"
# Disable CUDA VMM (Virtual Memory Management) if libfabric transport fails
export NVSHMEM_DISABLE_CUDA_VMM="1"
```
*Note: When launching your job on Slingshot via Slurm, you may need to add `--mpi=pmi2` to your `srun` command for the bootstrap to function correctly.*

## NVSHMEM on InfiniBand (HDR/NDR)

NVSHMEM excels on InfiniBand by using InfiniBand GPUDirect Async (IBGDA) to completely bypass the CPU for fine-grained operations.

### Essential Variables
```bash
# Increase the number of Queue Pairs (QPs) per device for high-core-count systems
export NVSHMEM_IB_NUM_RC_PER_DEVICE="4"  # Default is often 1
# Set the InfiniBand Service Level (useful for enabling Adaptive Routing)
export NVSHMEM_IB_SL="1"
```

## General Sizing & Binding

Regardless of the network, always ensure your symmetric heap is large enough and your CPU processes are bound closely to the GPU.

```bash
# Define the symmetric heap size per PE (Processing Element)
export NVSHMEM_SYMMETRIC_SIZE="20G"
```

**Binding:** NVSHMEM spawns a proxy thread. Ensure every process has exclusive access to the required CPU resources (see the Affinity pages) to avoid performance regressions caused by thread contention.
