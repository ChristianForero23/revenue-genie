# job_eval_gen_rvn_faredata

Evaluation of the Genie space `gen_rvn_faredata`. Databricks Asset Bundle `vis_com_ba_rvn_job_eval_gen_rvn_faredata`
(family `ba_rvn`, domain COM), deployed apart from the space.

| Path | Content |
|---|---|
| `databricks.yml` | Variables and targets (`dev`, `qa`, `prd`) |
| `resources/job_eval_gen_rvn_faredata.job.yml` | Job: Genie benchmarks and evaluation of answers; fails below the thresholds |
| `src/evaluation/` | Benchmarks of Genie, evaluation of answers, dataset and scorers of MLflow |
| `src/notebooks/` | Evaluation round run by hand, and update of dataset and scorers |
| `tests/` | Local checks |

## What it receives from the Genie space

It does not read the files of `genie/`. It works with what the deployment of the space leaves in Databricks:

| Input | Variable | Use |
|---|---|---|
| The Genie space | `wf_genie_space_id` | Questions are asked to it and its benchmarks are run |
| Questions table | `wf_eval_questions` | Builds the MLflow dataset (notebook, **Update questions = yes**) |

The questions table has one row per question, with the columns `orden`, `caso`, `pregunta`, `seguimientos`,
`tipo`, `bloque`, `sql_referencia`, `guidelines` and `esperado`. If it is missing or lacks a column, the notebook
stops with a message.

## Checks and deployment

Run from this folder (Python with `pyyaml` and `pytest`):

```powershell
python -m pytest tests
```
```powershell
databricks bundle validate -t dev
```
```powershell
databricks bundle deploy -t dev
```

Deploy after the Genie space: the questions table is created by its deployment.
