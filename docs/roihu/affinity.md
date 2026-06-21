# CPU & GPU Affinity on Roihu (GH200)

Roihu uses NVIDIA GH200 Grace Hopper superchips. Each node consists of 4 Grace-Hopper superchips.
The Grace CPU and Hopper GPU within each superchip are connected via a high-speed coherent NVLink-C2C interface, creating a tightly coupled heterogeneous architecture.

Proper CPU-to-GPU binding is **critical** on Roihu to minimize latency and maximize bandwidth. Processes must be pinned to the CPU cores physically closest to the GPU they are using.

## Slurm `srun` Binding Strategies

On Roihu, it is generally recommended to explicitly bind tasks to physical cores rather than allowing the OS scheduler to migrate them.

```bash
# Example for 1 MPI task per superchip (4 tasks per node)
# with 18 OpenMP threads per task (72 cores per superchip)
#SBATCH --ntasks-per-node=4
#SBATCH --cpus-per-task=18

# Use --cpu-bind=cores in srun to prevent migration
srun --ntasks-per-node=4 \
     --cpus-per-task=18 \
     --cpu-bind=cores \
     ./your_application
```

### Key Flags
- `--cpu-bind=cores`: Binds tasks to specific physical cores. This is essential for maintaining local memory access.
- `--cpus-per-task=<N>`: For hybrid MPI+OpenMP applications, ensure this matches the number of threads per MPI rank.

## OpenMP Thread Affinity

For hybrid applications, use the following OpenMP environment variables to pin threads and verify binding:

```bash
# Bind threads to physical cores
export OMP_PLACES=cores
# Spread threads out across the allocated resources
export OMP_PROC_BIND=spread
# Match the thread count to the allocated CPUs per task
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}

# Optional: Print thread affinity for verification
export OMP_DISPLAY_AFFINITY=true
export OMP_AFFINITY_FORMAT="Process %P level %L thread %0.3n affinity %A"
```

## GPU Visibility

To ensure each MPI rank only sees its assigned GPU, export `CUDA_VISIBLE_DEVICES` based on the local Slurm task ID:

```bash
export CUDA_VISIBLE_DEVICES=$SLURM_LOCALID
```

*(Note: Depending on the specific MPI and CUDA versions on Roihu, this might be handled automatically or via a wrapper script. A manual export in the batch script or a wrapper is a safe fallback.)*
