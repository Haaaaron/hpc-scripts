# MPI Tuning

MPI (Message Passing Interface) tuning depends heavily on the vendor implementation (e.g., Cray MPICH vs. Open MPI vs. HPC-X) provided on your cluster.

## MPI on Slingshot 11 (Cray MPICH)

Cray MPICH is the recommended MPI implementation for Slingshot. It uses the `libfabric` (OFI) provider directly.

### Message Matching
```bash
# Enable hardware-accelerated message matching (usually the default)
export FI_CXI_RX_MATCH_MODE="hybrid"
```
*Setting this to `hardware` may provide minor gains but risks job failure if hardware queues are exhausted.*

### GPU-Awareness
For Cray MPICH to correctly pass GPU pointers directly (without staging through host memory), you must enable GPU support:
```bash
export MPICH_GPU_SUPPORT_ENABLED="1"
```

## MPI on InfiniBand (UCX & HPC-X)

Modern MPI distributions on InfiniBand typically rely on UCX as the underlying transport layer.

### CUDA-Awareness
Ensure your MPI distribution is compiled with CUDA support. You can verify this by running simple MPI ping-pong tests with device pointers.

### Collective Offload (SHARP)
If your network supports SHARP (Scalable Hierarchical Aggregation and Reduction Protocol), ensure it is enabled in your HPC-X/UCX configuration to offload MPI collectives (like `MPI_Allreduce`) directly to the switch silicon.

```bash
# Example UCX variable to ensure SHARP is utilized (if available and configured by admins)
export UCX_TLS="rc,ud,sm,sharp"
```

## Process Binding (Critical)

Regardless of the network, use explicit process binding in your launcher (`srun` or `mpirun`/`mpiexec`).
Migration of MPI ranks across NUMA domains will severely degrade latency and bandwidth. Refer to the specific machine's Affinity & Binding documentation.
