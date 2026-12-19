# gen_rvn_faredata

Genie space where Revenue Management analysts ask in Spanish about Tailspin minimum fares against the competition.
Databricks Asset Bundle `vis_com_ba_rvn_gen_rvn_faredata` (family `ba_rvn`, domain COM).

```
Gold -> dya_fac_rvn_faredata_mv -> dya_fac_rvn_faredata_metric_vw -> fn_rvn_* -> Genie
                cfg_rvn_* (routes, thresholds, regions) feed the views and functions
```

| Path | Content |
|---|---|
| `databricks.yml` | Variables and targets (`dev`, `qa`, `prd`): environment values |
| `resources/` | Bundle resources: the Genie space. The objects are created before it by `deploy_objects.py` (predeploy) |
| `src/sql/` | Config tables, materialized view, metric view, functions (one file each) and grants |
| `src/genie/` | Sources of the space. `build_geniespace.py` turns them into `resources/gen_rvn_faredata.geniespace.yml` |
| `src/scripts/` | `common` (variables, connection), `deployment` (objects, questions table, space) |
| `tests/` | `unit` (local), `data_validation` (against Gold), `benchmarks` (questions, references and guidelines) |
| `docs/` | [Deployment](docs/deployment.md), [decisions](docs/decisions.md), [results](docs/results.md) |

The evaluation is deployed apart, from [`ba_rvn/jobs/job_eval_gen_rvn_faredata`](../../jobs/job_eval_gen_rvn_faredata/README.md). It does not read this folder:
it evaluates the space and reads the questions that the deployment publishes in a table.

## Setup and checks

None of them connects to Databricks. Run from this folder (the `.venv` is also the Python of the predeploy script):

```powershell
python -m venv .venv
```
```powershell
.venv\Scripts\python -m pip install -r requirements-dev.txt
```
```powershell
.venv\Scripts\python -m pytest tests/unit
```

## How to change things

| Change | Where | Then |
|---|---|---|
| Catalog, schema, warehouse, space, groups | `databricks.yml` (and the same values in `jobs/job_eval_gen_rvn_faredata/databricks.yml`) | deploy |
| Add or remove a route, or change a threshold | `src/sql/config/routes.csv` | `build_geniespace.py`, deploy |
| A calculation | `src/sql/functions/` | deploy |
| Behavior or wording of Genie | `src/genie/instructions.md`, `example_queries/` | `build_geniespace.py`, deploy |
| Questions of the evaluation | `tests/benchmarks/genie_benchmarks.sql`, `guidelines.py` | `build_geniespace.py`, deploy; notebook with Update questions |
| Grading criteria (scorers) | `jobs/job_eval_gen_rvn_faredata/src/evaluation/scorers.py` | notebook with Update scorers |

## Language

Code, files, comments, documentation and what Genie reads or shows (instructions, questions, criteria, object
comments) are in English. Genie answers in Spanish. The names of existing Databricks objects, data values and the
keys stored in MLflow stay in Spanish.
