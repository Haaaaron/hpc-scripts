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

    classDef default fill:#f4f4f4,stroke:#333,stroke-width:1px,color:#000;
    classDef layer fill:#e1f5fe,stroke:#0288d1,stroke-width:2px,color:#000;
    
    class APP,MPI,NCCL,NVSHMEM,UCX,OFI,VERBS,CXI,IB,SLING default;
```

## Structure

- **Networks**: Hardware-specific network tuning and features (e.g., Slingshot 11, InfiniBand).
- **Libraries**: Communication library tuning variables and best practices (e.g., NCCL, NVSHMEM, MPI).

When running jobs on a specific machine, consult both its specific **Affinity & Binding** page (under its machine name) and the relevant **Common** pages here based on the network fabric that the machine uses.
