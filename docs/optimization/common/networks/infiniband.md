# InfiniBand (HDR/NDR) Tuning

NVIDIA Quantum InfiniBand (HDR at 200 Gb/s, NDR at 400 Gb/s) is a low-latency, high-bandwidth interconnect used in systems like Roihu. To achieve peak performance for distributed AI training and HPC applications, tuning must be tailored to the specific bottleneck of your workload.

---

## 1. Identifying the Bottleneck

Before applying optimizations, determine what is limiting your application's scalability:

| Bottleneck | Symptoms | Profiling Indicators |
|---|---|---|
| **Network-Bound** | Application waits on MPI collectives (`Allreduce`) or data transfers. | High `Wait` times in `nsys` timelines; low InfiniBand throughput compared to theoretical limits. |
| **Memory-Bound** | Data cannot reach the HCA fast enough; processing stalls waiting for RAM/PCIe. | Low bandwidth in `nccl-tests` (intra-node NVLink/PCIe tests fail to hit >90% peak). |
| **Compute-Bound** | CPUs are pegged at 100% just managing the network traffic instead of computing. | High OS/kernel time; application logic starves for CPU cycles during communication phases. |

---

## 2. Network-Bound Tuning

When the network fabric itself is saturated or struggling with latency, the goal is to push more concurrent data and avoid congestion.

### Concurrency and Buffer Sizes
Increase the number of queue pairs (QPs) and buffer sizes to keep the network pipes full, especially for large message transfers (common in AI tensor reductions).

```bash
export NCCL_BUFFSIZE=8388608             # Increase to 8MB for large message throughput
export NCCL_IB_QPS_PER_CONNECTION=2      # Or 4, to push concurrent data streams
```

### Adaptive Routing (AR)
Quantum-2 (NDR) and newer HDR setups support Adaptive Routing, which dynamically balances traffic across multiple switch paths to reduce head-of-line blocking.

```bash
export NCCL_IB_ADAPTIVE_ROUTING=1
```

### Multi-Rail Configurations
If your node has multiple InfiniBand HCAs, force UCX to stripe data across all available network rails.

```bash
export UCX_MAX_RNDV_RAILS=2              # Adjust to match the number of HCAs per node
export UCX_NET_DEVICES=mlx5_0:1,mlx5_1:1 # Explicitly bind to HCAs
```

---

## 3. Memory-Bound Tuning

If your application is starving for data, the bottleneck usually lies in how memory moves across the PCIe bus or between NUMA sockets.

### NUMA Affinity
Cross-socket traffic will severely degrade bandwidth. You must ensure that the GPU and the MPI process communicate via the InfiniBand NIC attached to their local PCIe root complex.

!!! warning "Strict NUMA Enforcement"
    Always use `srun --cpu-bind=...` or `mpirun --bind-to core` to lock processes. Use `nvidia-smi topo -m` to verify that your selected GPU (`GPU0`) shares an affinity with your selected NIC (`mlx5_0`).

### PCIe Relaxed Ordering
Relaxed ordering allows the PCIe controller to process memory transactions out of strict sequence, significantly reducing memory bottlenecks over the PCIe bus on supported platforms (like ARM Grace or modern x86).

```bash
export NCCL_IB_PCI_RELAXED_ORDERING=1
```

---

## 4. Compute-Bound Tuning

InfiniBand's primary architectural advantage is its ability to offload transport work. If your CPU is bogged down managing network stacks, you must aggressively enable kernel bypass.

### GPUDirect RDMA (GDR)
GPUDirect RDMA allows InfiniBand NICs to read and write directly to GPU memory, bypassing the CPU and system RAM completely.

!!! tip "Freeing CPU Cycles"
    Enabling GDR is critical. It transforms communication from a CPU-intensive task into a pure hardware offload.

```bash
export NCCL_NET_GDR_LEVEL=SYS          # Forces GPUDirect RDMA. Use 'PIX' if GPUs share a PCIe switch.
export UCX_IB_GPU_DIRECT_RDMA=yes      # Enables GDR in the UCX transport layer
export NCCL_GDR_COPY_FLUSH_DISABLE=1   # Optimization to reduce CPU polling overhead
```

---

## 5. Switch-Level Offloading (SHARP)

Scalable Hierarchical Aggregation and Reduction Protocol (SHARP) offloads collective operations (like `AllReduce`) directly to the InfiniBand switch silicon.

!!! info "When to use SHARP"
    By offloading the math to the switch, SHARP reduces network round-trips from $O(\log N)$ to $O(1)$. It is highly recommended to enable SHARP in your MPI and NCCL configurations when performing large-scale AI training.
