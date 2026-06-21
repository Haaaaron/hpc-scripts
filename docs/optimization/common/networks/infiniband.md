# InfiniBand (HDR/NDR) Tuning

NVIDIA Quantum InfiniBand (HDR at 200 Gb/s, NDR at 400 Gb/s) is a low-latency, high-bandwidth interconnect used in systems like Mahti and Roihu.
Optimizing InfiniBand centers heavily on GPUDirect RDMA and leveraging switch-level features like SHARP and Adaptive Routing.

## GPUDirect RDMA

GPUDirect RDMA allows network interface cards (NICs) to read and write directly to GPU memory, bypassing the CPU completely. This is critical for NCCL and NVSHMEM.

- Ensure your communication libraries explicitly bind to the correct InfiniBand devices (e.g., `mlx5_0`, `mlx5_1`).
- You must ensure proper NUMA affinity so that the GPU communicates via the NIC that is on the same PCIe root complex. Cross-socket traffic will severely degrade bandwidth.

## Switch-Level Optimizations

### Adaptive Routing (AR)

Quantum-2 (NDR) and newer HDR setups support Adaptive Routing, which dynamically balances traffic across multiple paths to reduce congestion.

- **Library Support:** Ensure your libraries are configured to leverage it (e.g., `NCCL_IB_ADAPTIVE_ROUTING=1`, or setting the correct InfiniBand Service Level `SL`).

### SHARP

Scalable Hierarchical Aggregation and Reduction Protocol (SHARP) offloads collective operations (like `AllReduce`) to the switch silicon.

- By offloading the math, SHARP reduces network round-trips from $O(\log N)$ to $O(1)$.
- It is highly recommended to enable SHARP in your MPI and NCCL configurations when performing large-scale training or reductions.
