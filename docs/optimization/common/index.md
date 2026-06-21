# Optimization & Tuning Database

This section contains common tuning strategies and environment variables that are universally applicable to high-performance networks and communication libraries.

Because many clusters share underlying network architectures (e.g., Slingshot or InfiniBand), the configurations required to get maximum performance out of libraries like NCCL, NVSHMEM, or MPI are often identical across different supercomputers.

## HPC Communication Stack

To effectively tune a cluster, it is helpful to understand how the different software libraries and hardware protocols interact. The diagram below maps the typical HPC communication stack from the application layer down to the network fabric.

```mermaid
flowchart TD
    subgraph Layer1 [Application Layer]
        APP["Scientific Application"]
    end

    subgraph Layer2 [Communication Libraries]
        MPI["MPI (e.g., OpenMPI, Cray MPICH)"]
        NCCL["NCCL (NVIDIA Collective Comm.)"]
        NVSHMEM["NVSHMEM (PGAS for GPUs)"]
    end

    subgraph Layer3 [Transport Middleware]
        UCX["UCX (Unified Communication X)"]
        OFI["OFI / libfabric"]
    end

    subgraph Layer4 [Low-Level Drivers & Protocols]
        VERBS["IB Verbs / RDMA CM"]
        CXI["CXI Provider"]
    end

    subgraph Layer5 [Network Fabric]
        IB["InfiniBand (HDR/NDR)"]
        SLING["HPE Slingshot 11"]
    end

    APP --> MPI
    APP --> NCCL
    APP --> NVSHMEM

    %% Middleware bindings
    MPI -- "InfiniBand / NVIDIA" --> UCX
    MPI -- "Slingshot / Cray" --> OFI
    
    NCCL -- "InfiniBand" --> UCX
    NCCL -- "aws-ofi-nccl" --> OFI
    
    NVSHMEM -- "IBGDA" --> VERBS
    NVSHMEM -- "OFI transport" --> OFI

    %% Driver bindings
    UCX --> VERBS
    OFI --> CXI
    OFI --> VERBS

    %% Hardware bindings
    VERBS --> IB
    CXI --> SLING


```

### Stack Components Explained

Understanding the roles of these layers helps clarify why certain environment variables are necessary:

#### Communication Libraries
- **MPI**: The standard message-passing interface used for CPU and GPU communication. (e.g., Cray MPICH on Slingshot, OpenMPI on InfiniBand).
- **NCCL**: NVIDIA's Collective Communication Library, highly optimized for GPU-to-GPU collectives (AllReduce, AllGather) over NVLink and RDMA.
- **NVSHMEM**: A Partitioned Global Address Space (PGAS) library for fine-grained, one-sided GPU communication.

#### Transport Middleware
- **UCX (Unified Communication X)**: A high-performance networking middleware framework. It is the dominant transport layer for InfiniBand clusters and serves as the backend for many MPI distributions and NCCL (via InfiniBand).
- **OFI / libfabric (Open Fabric Interfaces)**: A middleware layer similar to UCX, but fundamentally required for HPE Cray Slingshot networks. It translates high-level library calls (like MPI or `aws-ofi-nccl`) into the specific low-level hardware operations required by Slingshot.

#### Low-Level Drivers & Protocols
- **IB Verbs (InfiniBand Verbs)**: The low-level API and driver set used to interact directly with InfiniBand Network Interface Cards (NICs). It provides the core RDMA (Remote Direct Memory Access) capabilities that allow GPUs to bypass the CPU.
- **CXI Provider (Cassini)**: The specific low-level hardware interface/driver for the HPE Slingshot 11 network interface cards (Cassini ASIC). `libfabric` uses the CXI provider to talk to the Slingshot hardware.

## Structure

- **Networks**: Hardware-specific network tuning and features (e.g., Slingshot 11, InfiniBand).
- **Libraries**: Communication library tuning variables and best practices (e.g., NCCL, NVSHMEM, MPI).

When running jobs on a specific machine, consult both its specific **Affinity & Binding** page (under its machine name) and the relevant **Common** pages here based on the network fabric that the machine uses.
