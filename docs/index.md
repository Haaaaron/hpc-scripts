# HPC Scripts

Centralized catalog of HPC test, profiling, and benchmarking scripts.

All scripts can be **copy-pasted** directly from their pages.
They are also available as raw files in [`scripts/`](https://github.com/your-username/hpc-scripts/tree/main/scripts) for direct use with `git clone`.

## Why this exists

Scripts for testing, profiling, and benchmarking on remote HPC machines kept
getting scattered across project repos and eventually deleted. This repo is
the single place to keep them.

## How to use

**Browse the site** — navigate to the machine and project you need, copy the
script from the page.

**Or clone onto the cluster and use directly:**

```bash
git clone https://github.com/your-username/hpc-scripts.git ~/hpc-scripts
cd ~/hpc-scripts
sbatch scripts/roihu/hila/batch-hila-test.sh
```

Update any time with:

```bash
git -C ~/hpc-scripts pull
```

## Layout

| Directory | Machine |
|---|---|
| [`roihu/`](roihu/index.md) | CSC Roihu — GH200 (Grace Hopper) |
| [`thea/`](thea/index.md) | Thea |
| [`mahti/`](mahti/index.md) | CSC Mahti — A100 |
| [`lumi/`](lumi/index.md) | EuroHPC LUMI — AMD MI250X |
| [`common/`](common.md) | Machine-agnostic helpers (no `#SBATCH` headers) |

See [Machines](machines.md) for hardware specs, module loads, Slurm partitions,
and known issues for each cluster.

## Adding a script

1. Drop the `.sh` file under `scripts/<machine>/<project>/`
2. Add or update the corresponding `docs/<machine>/<project>.md` page —
   embed the script content using:

    ````markdown
    ```bash title="my-script.sh"
    \--8<-- "scripts/roihu/hila/my-script.sh"
    ```
    ````

3. Commit and push.
