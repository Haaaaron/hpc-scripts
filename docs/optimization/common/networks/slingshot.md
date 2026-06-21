# Slingshot 11 Tuning

HPE Slingshot 11 is a high-performance Ethernet-based network interconnect (CXI fabric) used in exascale and pre-exascale systems like LUMI and Frontier.
Optimal performance on Slingshot requires relying on the `libfabric` (OFI) provider and tuning for its specific hardware queues.

## Libfabric (OFI) & CXI

The fundamental interface to Slingshot 11 is the CXI (Cassini) libfabric provider. Direct verbs or raw sockets are not recommended.

### Key Environment Variables

- `FI_CXI_OPTIMIZED_MRS="false"`
  *Crucial for NCCL and NVSHMEM.* Disables a memory registration optimization that is often incompatible with GPU memory buffers on Slingshot-11.
- `FI_CXI_RX_MATCH_MODE="hybrid"`
  *Crucial for MPI.* Enables hybrid hardware/software accelerated message matching. Setting this to `hardware` may exhaust hardware queues on large jobs.
- `FI_CXI_DEFAULT_CQ_SIZE="131072"`
  Increases the completion queue size to handle high-throughput GPU-to-GPU traffic.

## General TCP & Sysctl (Host Level)

If your application falls back to TCP rather than utilizing libfabric directly, ensure the host system is tuned:

- Increase `net.core.rmem_max` and `net.core.wmem_max` (often 8MB+).
- Use Fair Queuing (`fq`) on the high-speed network interfaces (`hsn0`, `hsn1`, etc.) via `tc` to manage congestion.
- Ensure the interface queues are maximized (e.g., `ethtool -L hsn0 rx 16 tx 16`).
*(Note: These are usually set by system administrators).*
