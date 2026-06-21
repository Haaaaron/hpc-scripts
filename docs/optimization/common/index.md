# Optimization & Tuning Database

This section contains common tuning strategies and environment variables that are universally applicable to high-performance networks and communication libraries.

Because many clusters share underlying network architectures (e.g., Slingshot or InfiniBand), the configurations required to get maximum performance out of libraries like NCCL, NVSHMEM, or MPI are often identical across different supercomputers.

## Structure

- **Networks**: Hardware-specific network tuning and features (e.g., Slingshot 11, InfiniBand).
- **Libraries**: Communication library tuning variables and best practices (e.g., NCCL, NVSHMEM, MPI).

When running jobs on a specific machine, consult both its specific **Affinity & Binding** page (under its machine name) and the relevant **Common** pages here based on the network fabric that the machine uses.
