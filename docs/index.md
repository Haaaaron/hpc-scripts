# HPC Scripts

Centralized catalog of HPC test, profiling, and benchmarking scripts, as well as hardware and network optimization guides.

All scripts can be **copy-pasted** directly from their respective pages. 

## Layout

| Section | Description |
|---|---|
| **Common Scripts** | Machine-agnostic helpers (no `#SBATCH` headers). Can be used on any cluster. |
| **Roihu Scripts** | CSC Roihu (GH200 Grace Hopper) script database categorized by project. |
| **LUMI Scripts** | EuroHPC LUMI (AMD MI250X) script database categorized by project. |
| **Optimizations** | Deep-dive guides into HPC software stacks and network tuning (e.g. InfiniBand, UCX, NCCL) for compute, memory, and network-bound workloads. |

## Why this exists

Scripts for testing, profiling, and benchmarking on remote HPC machines kept getting scattered across project repos and eventually deleted. This repo serves as a single, organized place to keep them, alongside crucial optimization knowledge for maximizing performance on these specific clusters.
