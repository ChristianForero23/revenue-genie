# Deployment

Two bundles, deployed apart. Neither reads the files of the other: they meet in Databricks.

| Bundle | Folder | Deploys |
|---|---|---|
| `vis_com_ba_rvn_gen_rvn_faredata` | `ba_rvn/genie/gen_rvn_faredata` | Objects (predeploy script) and Genie space |
| `vis_com_ba_rvn_job_eval_gen_rvn_faredata` | `ba_rvn/jobs/job_eval_gen_rvn_faredata` | Job `job_eval_gen_rvn_faredata` and the evaluation notebook |

```
genie/gen_rvn_faredata   bundle deploy
  predeploy: deploy_objects.py -> tables, views, functions, grants, questions table ─┐
  Genie space ─────────────────────────────────────────────────────────────────────┐ │
job_eval_gen_rvn_faredata  evaluation                                                  │ │
  reads the space (wf_genie_space_id) <─────────────────────────────────────────────┘ │
  reads the questions table (wf_eval_questions) <───────────────────────────────────────┘
```

The contract between both: the id of the space and the questions table (`eval_gen_rvn_faredata_preguntas`,
columns in `src/scripts/deployment/questions.py`). Its values are written in both `databricks.yml`.

Status (2026-11-26): prepared, **not executed**. The SQL of `dev` matches what existed before, except
the materialized view (routes by join) and the config tables (values from `routes.csv`, same data).
The questions table produces the same 49 dataset records as before (checked with a read-only query).
`databricks bundle validate -t dev` passes in both bundles. The predeploy script, the grants and the `prd`
target have never run.

## Before the first deployment

1. Complete every `TO_BE_DEFINED` of the target in both `databricks.yml`. The host and the service principal of
   `qa` and `prd` are not in the file: the pipeline takes them from its variable group (`DATABRICKS_HOST` and
   `--var wf_run_as_sp=...`). Locally the host comes from the CLI profile.
   The predeploy script stops the deployment if the SQL needs a value that is missing (today, the analysts group).
2. Permissions of whoever deploys (service principal in `qa` and `prd`): USE CATALOG and SELECT on Gold; USE CATALOG,
   USE SCHEMA, CREATE TABLE, CREATE MATERIALIZED VIEW and CREATE FUNCTION on the destination; CAN USE on the
   warehouse; MANAGE or ownership of the objects to grant access. The identity of the evaluation needs SELECT on
   the questions table.
3. The machine that deploys runs the predeploy script: Python with `requirements-dev.txt` (the `.venv` active)
   and `DATABRICKS_CONFIG_PROFILE`. `experimental.scripts` is an experimental option of the CLI.
4. Existing space: without binding it, the deployment creates another one. Check that the CLI accepts
   `genie_spaces` in `databricks bundle deployment bind`. `mode: development` also adds a prefix to names.
5. Existing access: deploying the space **replaces** its permissions with the two groups. People with individual
   access must be in the groups first. Grants on functions and views are preserved.
6. In an environment that already has `dya_fac_rvn_faredata_mv`, the deployment keeps it. To apply the version that
   reads the routes from `cfg_rvn_mercados_region`, run `deploy_objects.py` once with `--replace-materialized-view`:
   it recomputes the whole history (about 2 minutes in the prototype). Until then that view keeps its own list
   of routes, so a route added to `routes.csv` has no data.

## Steps

Authentication: `DATABRICKS_CONFIG_PROFILE` (or `--profile`) and, with Azure CLI, `DATABRICKS_AUTH_TYPE=azure-cli`.

Check, without changing anything, from `genie/gen_rvn_faredata` (the last one lists the SQL; `--show` prints it complete):

```powershell
.venv\Scripts\python -m pytest tests/unit
```
```powershell
databricks bundle validate -t dev
```
```powershell
.venv\Scripts\python src/scripts/deployment/deploy_objects.py --target dev --dry-run
```

From `jobs/job_eval_gen_rvn_faredata`: `databricks bundle validate -t dev` and `python -m pytest tests`.

1. From `genie/gen_rvn_faredata`, with the `.venv` active: creates the objects and the questions table, then the space.

```powershell
databricks bundle deploy -t dev
```

2. From `jobs/job_eval_gen_rvn_faredata`: deploys the evaluation job and the notebook.

```powershell
databricks bundle deploy -t dev
```

`deploy_objects.py --target dev --steps <steps>` runs only some steps, without deploying the space. While the space
is not bound, update its definition with `update_space.py --target dev` instead of deploying it. That script is
for local use: in the pipeline the space is written only by `databricks bundle deploy`, and the script refuses to
update when it detects CI (it only allows `--verify-only`).

## Validation

| Check | Command | Expected |
|---|---|---|
| Metric view against Gold | `run_sql.py --target dev tests/data_validation/04_metric_view_vs_gold.sql` | 7 of 7 without differences |
| Freshness | same with `05_view_freshness.sql` | `al_dia = true` |
| Functions | `tests/benchmarks/validate_functions.py --target dev` | 23 of 23 |
| Space | `update_space.py --target dev --verify-only` | everything OK |
| Genie | `databricks bundle run job_eval_gen_rvn_faredata -t dev`, from `jobs/job_eval_gen_rvn_faredata` | above the thresholds |

The benchmark ids were renamed: before the first evaluation, run the notebook of `jobs/job_eval_gen_rvn_faredata` with
**Update questions = yes**. The `pct_aprobadas_<group>` metrics start a new series; the overall ones continue.

## Rollback

Check out the previous tag and deploy again. The state before this structure is `baseline-2026-11-25`: a single
bundle in `genie/`, without predeploy script. Going back to another version of the materialized view needs
`--replace-materialized-view`.

## Migration to another catalog

Change `wf_catalog_semantic` and `wf_schema_semantic`, deploy as a new environment, validate, and point the space
to it. In `jobs/job_eval_gen_rvn_faredata`, change `wf_eval_questions` and `wf_eval_dataset`. The old objects are not deleted.
