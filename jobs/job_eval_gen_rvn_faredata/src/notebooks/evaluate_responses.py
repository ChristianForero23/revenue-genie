# Databricks notebook source
# MAGIC %md
# MAGIC # Evaluation of answers · Genie gen_rvn_faredata
# MAGIC
# MAGIC Runs an **evaluation round** of the Genie space with the dataset and scorers of its MLflow experiment.
# MAGIC Space, experiment, dataset and questions table come from `databricks.yml` of `job_eval_gen_rvn_faredata`. The questions are the ones
# MAGIC that the deployment of the space published in the questions table.
# MAGIC
# MAGIC 1. **Round**: what this run measures.
# MAGIC 2. **Target**: environment.
# MAGIC 3. **Update scorers = yes** if a criterion changed (`evaluation/scorers.py`);
# MAGIC    **Update questions = yes** if the space was deployed with new questions.
# MAGIC 4. **Run all** (serverless). It takes 5 to 10 minutes.
# MAGIC
# MAGIC Results: **Evaluation runs**, **Traces** (tags `ronda`, `grupo`, `caso`) and **Agent versions**.

# COMMAND ----------

# MAGIC %pip install "mlflow[databricks]>=3.1" --quiet
# MAGIC %restart_python

# COMMAND ----------

dbutils.widgets.text("round", "", "Round (what it measures)")
dbutils.widgets.text("target", "dev", "Target")
dbutils.widgets.text("threshold", "", "Threshold (empty: the one of the target)")
dbutils.widgets.dropdown("update_scorers", "no", ["no", "yes"], "Update scorers")
dbutils.widgets.dropdown("update_questions", "no", ["no", "yes"], "Update questions (dataset)")

label = dbutils.widgets.get("round").strip()
if not label:
    raise ValueError("Write in the widget «Round» what this run measures")

# COMMAND ----------

import sys
from pathlib import Path

notebook_path = dbutils.notebook.entry_point.getDbutils().notebook().getContext().notebookPath().get()
sys.path.insert(0, str(Path("/Workspace" + notebook_path).parents[1]))
from evaluation import evaluate_responses, prepare_experiment, settings  # noqa: E402

config = settings.load(dbutils.widgets.get("target"),
                       required=("wf_genie_space_id", "wf_eval_experiment", "wf_eval_dataset"))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Evaluation

# COMMAND ----------

scorers = dbutils.widgets.get("update_scorers") == "yes"
questions = dbutils.widgets.get("update_questions") == "yes"
if scorers or questions:
    settings.load(dbutils.widgets.get("target"),
                  required=("wf_warehouse_id", "wf_judge_endpoint", "wf_eval_questions"))
    prepare_experiment.prepare(config, dataset=questions, scorers=scorers)

result = evaluate_responses.evaluate(
    space_id=config["wf_genie_space_id"],
    threshold=float(dbutils.widgets.get("threshold") or config["wf_response_threshold"]),
    label=label,
    experiment=config["wf_eval_experiment"],
    dataset=config["wf_eval_dataset"],
    fail=False,
)

# COMMAND ----------

# MAGIC %md
# MAGIC ## Summary

# COMMAND ----------

import pandas as pd

m = result["metricas"]
print(f"Round: {label}  ·  agent version: {result['version_agente']}  ·  run: {result['run_id']}")
print(f"Passed: {m.get('pct_aprobadas_general', 0):.0f} %  "
      f"({int(m['preguntas_aprobadas'])} of {int(m['preguntas'] - m['calificaciones_con_error'])} graded questions)  ·  "
      f"{'PASSED' if result['aprobado'] else 'BELOW THE THRESHOLD'}")
display(pd.DataFrame([(k.replace("pct_", ""), v) for k, v in m.items() if k.startswith("pct_")],
                     columns=["indicator", "percentage"]))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Detail by question
# MAGIC «si» = meets, «no» = does not meet, «-» = does not apply, «error» = the scorer failed.

# COMMAND ----------

display(pd.DataFrame(result["preguntas"]).sort_values(["aprobada", "caso"]))
