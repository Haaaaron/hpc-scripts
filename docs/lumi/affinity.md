# CPU & GPU Affinity on LUMI (MI250X)

LUMI-G nodes are equipped with AMD MI250X GPUs. Each node has 4 physical MI250X GPUs, which are presented as 8 Graphics Compute Dies (GCDs).
Correct CPU and GPU binding is essential due to the specific NUMA topology where each GCD is linked to a specific NUMA node.

LUMI-G nodes use a "low-noise" mode that reserves one core for the OS and disables one core in each of the 8 L3 regions, leaving **56 cores available** per node. Requests for 64 cores per node will fail.

## CPU Binding with `srun`

Binding tasks to specific CPUs ensures that processes stay on the cores closest to their assigned memory and GPU.

### Explicit Mapping (`map_cpu`)

To explicitly map tasks to specific CPU IDs, use `--cpu-bind=map_cpu:<list>`. This is the recommended approach for exact control over LUMI-G.

For an 8-MPI-task job (1 MPI rank per GCD), the standard mapping string is:

```bash
srun --ntasks=8 --cpu-bind=map_cpu:49,57,17,25,1,9,33,41 ./your_application
```
*Note: This specific mapping avoids the disabled/OS cores and aligns with the 8 NUMA domains.*

## GPU Binding

Slurm-based GPU binding (like `--gpu-bind`) is **not recommended** on LUMI because it can interfere with Peer2Peer IPC for GPU-aware MPI. Instead, it is standard practice to manage GPU visibility through environment variables.

### Wrapper Script Pattern

Use a wrapper script to export `ROCR_VISIBLE_DEVICES` to match the local task ID (`SLURM_LOCALID`).

1. Create a script named `select_gpu`:
```bash
#!/bin/bash
export ROCR_VISIBLE_DEVICES=$SLURM_LOCALID
exec "$@"
```

2. Make it executable and use it with `srun`:
```bash
chmod +x ./select_gpu
srun --cpu-bind=map_cpu:49,57,17,25,1,9,33,41 ./select_gpu ./your_application
```

## Tools for Verification

- **Affinity mapping:** Use `rocm-smi --showtoponuma` to view the affinity between GPUs and NUMA nodes.
- **Binding verification:** To verify your current binding during a job, you can use `taskset -cp $$` inside the job or use the `lumi-CPEtools` module.
