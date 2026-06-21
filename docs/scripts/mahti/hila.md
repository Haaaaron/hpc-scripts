# Mahti — HILA

Scripts for HILA (suN_gauge_twist) on Mahti (A100, 4 GPUs/node).

---

## batch-suN-twist-mahti.sh — suN_gauge_twist production run { #batch-suN-twist }

Parameterised via positional args: `sbatch batch-suN-twist-mahti.sh <BETA> <TWIST> <VOL> <SURFACE_MEASURE>`

Key features:
- Runs on fast local `$TMP_DIR` storage during the job, migrates to scratch on exit
- `USR1`/`TERM` signal trap migrates data before the job is killed (Slurm timeout)
- `SURFACE_MEASURE` controls the measurement flag: `argument`, `absolute`, or `none`

```bash title="Usage"
sbatch batch-suN-twist-mahti.sh 1.85 1 8,8,8,8 argument
```

```bash title="scripts/mahti/hila/batch-suN-twist-mahti.sh" linenums="1"
--8<-- "scripts/mahti/hila/batch-suN-twist-mahti.sh"
```
