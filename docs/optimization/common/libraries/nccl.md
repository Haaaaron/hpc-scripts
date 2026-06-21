# NCCL Tuning

NVIDIA Collective Communication Library (NCCL) requires distinct configurations depending on the underlying fabric (Slingshot vs. InfiniBand).

## NCCL on Slingshot 11

When running on HPE Slingshot networks, NCCL leverages the `aws-ofi-nccl` plugin (or similar libfabric providers).

### Essential Variables
```bash
# Force the use of the libfabric plugin
export NCCL_NET="AWS Libfabric"
# Specify the high-speed network interfaces (hsn0, hsn1, etc.)
export NCCL_SOCKET_IFNAME="hsn"
# Crucial for compatibility with CXI provider
export FI_CXI_OPTIMIZED_MRS="false"
```

### GPUDirect RDMA & Performance
```bash
# Enable GPUDirect RDMA across PCIe boundaries
export NCCL_NET_GDR_LEVEL="PHB"  # or "5"
# Enable GDRcopy for reduced latency on small messages
export NCCL_GDRCOPY_ENABLE="1"
# Allow traffic to span multiple NICs if available
export NCCL_CROSS_NIC="1"
# Ensure enough channels are initialized for bandwidth
export NCCL_MIN_NCHANNELS="4"
```

## NCCL on InfiniBand (HDR/NDR)

NCCL is highly optimized for NVIDIA topologies out-of-the-box. Avoid over-tuning `NCCL_ALGO` unless benchmarking proves a regression.

### Essential Variables
```bash
# Explicitly set the HCA interfaces
export NCCL_IB_HCA="mlx5_0,mlx5_1,mlx5_2,mlx5_3"
# Enable GPUDirect RDMA
export NCCL_NET_GDR_LEVEL="SYS"  # or "PHB"
```

### Adaptive Routing & Troubleshooting
```bash
# Enable Adaptive Routing on supported Quantum switches
export NCCL_IB_ADAPTIVE_ROUTING="1"

# Force simple protocol if debugging performance drops
export NCCL_PROTO="Simple"
```

## Debugging

Always use logging to verify the transport path. Look for `NET/IB` or `NET/Libfabric` initialization to confirm the high-speed network is actually being used.

```bash
export NCCL_DEBUG="INFO"
export NCCL_DEBUG_SUBSYS="NET,INIT"
```
