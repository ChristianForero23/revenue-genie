"""Prepares the MLflow experiment of the evaluation of answers: dataset and registered scorers.

  - Dataset: Unity Catalog table (wf_eval_dataset) with the questions (inputs) and their expectations, built
    from the questions table that the deployment of the space publishes (wf_eval_questions).
  - Scorers: registered from scorers.py, with the warehouse and the judge of the target.
The job and the notebook evaluate with what is registered: run this when questions or criteria change.
clear=True deletes first the runs, traces and agent versions of the experiment.

Runs on Databricks (serverless, mlflow>=3.1), from notebooks/evaluate_responses.
"""
from __future__ import annotations

import importlib.util
import re
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(globals().get("__file__") or sys.argv[0]).resolve().parent
SCORERS = HERE / "scorers.py"
# Columns of the questions table: the contract with the deployment of the space.
QUESTION_COLUMNS = ("orden", "caso", "pregunta", "seguimientos", "tipo", "bloque", "sql_referencia",
                    "guidelines", "esperado")
TOKEN = re.compile(r"\$\{(wf_\w+)\}")


def read_questions(table: str) -> list[dict]:
    """Rows of the questions table, in their order. Fails if the table does not follow the contract."""
    from pyspark.sql import SparkSession
    spark = SparkSession.getActiveSession()
    if spark is None:
        raise RuntimeError("No Spark session: run it from a Databricks notebook")
    if not spark.catalog.tableExists(table):
        raise RuntimeError(f"Questions table {table} not found: deploy the Genie space first")
    df = spark.table(table)
    missing = set(QUESTION_COLUMNS) - set(df.columns)
    if missing:
        raise RuntimeError(f"Questions table {table} without the columns: {', '.join(sorted(missing))}")
    rows = [r.asDict() for r in df.select(*QUESTION_COLUMNS).orderBy("orden").collect()]
    if not rows:
        raise RuntimeError(f"Questions table {table} is empty")
    return rows


def records_of(rows: list[dict]) -> list[dict]:
    """Dataset records. The keys are the contract with the scorers."""
    records = []
    for r in rows:
        inputs = {"pregunta": r["pregunta"], "caso": r["caso"]}
        if r["seguimientos"]:
            inputs["seguimientos"] = list(r["seguimientos"])
        expectations = {"tipo": r["tipo"], "bloque": r["bloque"]}
        if r["sql_referencia"]:
            if not r["guidelines"]:
                raise ValueError(f"Question {r['caso']} has no guidelines")
            expectations["sql_referencia"] = r["sql_referencia"]
            expectations["guidelines"] = list(r["guidelines"])
        if r["esperado"]:
            expectations["esperado"] = r["esperado"]
        records.append({"inputs": inputs, "expectations": expectations})
    return records


def render_scorers(values: dict[str, str]) -> str:
    text = SCORERS.read_text(encoding="utf-8")
    missing = sorted({t for t in TOKEN.findall(text) if not values.get(t) or values[t] == "TO_BE_DEFINED"})
    if missing:
        raise RuntimeError("Values missing for the scorers: " + ", ".join(missing))
    return TOKEN.sub(lambda m: values[m.group(1)], text)


def load_scorers(values: dict[str, str]):
    """Module with the values replaced. It is a real file because MLflow stores the source of each scorer."""
    path = Path(tempfile.mkdtemp()) / "rendered_scorers.py"
    path.write_text(render_scorers(values), encoding="utf-8")
    spec = importlib.util.spec_from_file_location("rendered_scorers", path)
    module = importlib.util.module_from_spec(spec)
    sys.modules["rendered_scorers"] = module  # inspect.getsource needs the module
    spec.loader.exec_module(module)
    return module


def clear_history(experiment_id: str) -> None:
    import mlflow
    client = mlflow.MlflowClient()
    runs = client.search_runs([experiment_id], max_results=1000)
    for r in runs:
        client.delete_run(r.info.run_id)
    print(f"Runs deleted: {len(runs)}")
    deleted = 0
    while True:
        n = client.delete_traces(experiment_id=experiment_id, max_timestamp_millis=int(time.time() * 1000),
                                 max_traces=1000)
        deleted += n
        if n < 1000:
            break
    print(f"Traces deleted: {deleted}")
    total = 0
    while True:  # the search returns at most 50 versions per page
        models = client.search_logged_models(experiment_ids=[experiment_id], max_results=50)
        for m in models:
            client.delete_logged_model(m.model_id)
        total += len(models)
        if len(models) < 50:
            break
    print(f"Agent versions deleted: {total}")


def create_dataset(experiment_id: str, dataset: str, questions: str) -> int:
    """Recreates the dataset in Unity Catalog from the questions table and links it to the experiment."""
    from mlflow.genai import datasets
    records = records_of(read_questions(questions))
    try:
        datasets.delete_dataset(name=dataset)
        print(f"Previous dataset deleted: {dataset}")
    except Exception:  # noqa: BLE001  it did not exist
        pass
    datasets.create_dataset(name=dataset, experiment_id=experiment_id).merge_records(records)
    print(f"Dataset {dataset}: {len(records)} questions, from {questions}")
    return len(records)


def register_scorers(values: dict[str, str]) -> None:
    """Replaces the scorers of the active experiment and deletes the retired ones."""
    from mlflow.genai.scorers import delete_scorer
    module = load_scorers(values)
    for name in module.RETIRED + list(module.SCORERS):
        try:
            delete_scorer(name=name)
        except Exception:  # noqa: BLE001  it did not exist
            pass
    for name, s in module.SCORERS.items():
        s.register(name=name)
        print(f"Scorer registered: {name}")


def prepare(values: dict[str, str], dataset: bool = False, scorers: bool = False, clear: bool = False) -> None:
    """values: the variables of the target (settings.load)."""
    import mlflow
    mlflow.set_tracking_uri("databricks")
    active = mlflow.set_experiment(values["wf_eval_experiment"])
    if clear:
        clear_history(active.experiment_id)
    if dataset:
        create_dataset(active.experiment_id, values["wf_eval_dataset"], values["wf_eval_questions"])
    if scorers:
        register_scorers(values)
