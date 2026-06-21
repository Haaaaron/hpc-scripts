# CPU & GPU Affinity on Mahti (A100)

Mahti nodes contain 4x NVIDIA A100 GPUs and AMD EPYC 7H12 CPUs (2 sockets, 64 cores each = 128 cores total per node).
Proper affinity ensures that your processes are bound to CPU cores that are "close" (NUMA-local) to the allocated GPUs.

## GPU and CPU Allocation

When requesting GPUs, ensure you reserve an appropriate number of CPU cores per GPU to avoid bottlenecks. A common starting point is to reserve 16–32 CPU cores per A100 GPU.

```bash
# Example for a single GPU
#SBATCH --partition=gpusmall
#SBATCH --gres=gpu:a100:1
#SBATCH --cpus-per-task=32
```

## `srun` Binding

Always use `srun` to launch your applications on Mahti. Slurm automatically handles the binding of tasks to the allocated CPUs when `srun` is used.

## OpenMP Thread Affinity

If your application uses OpenMP threading, you should explicitly set thread affinity to prevent threads from migrating between cores, which can degrade performance.

Add the following to your batch script:

```bash
# Pin threads to physical cores
export OMP_PLACES=cores
# Bind threads (use 'spread' or 'close' depending on application needs)
export OMP_PROC_BIND=spread
# Match the thread count to the allocated CPUs per task
export OMP_NUM_THREADS=${SLURM_CPUS_PER_TASK:-1}
```

## Verifying Topology

To verify your current CPU/GPU topology and how processes are being mapped, you can use:

```bash
nvidia-smi topo -m
```

This will show the relationship between the GPUs and the NUMA domains/CPU sockets, allowing you to confirm that your tasks are running on the intended cores.
