"""Evaluates the answers of the Genie space with the dataset and scorers of the MLflow experiment.

  1. Registers the configuration of the space as an agent version.
  2. Runs mlflow.genai.evaluate: asks each question to Genie and leaves one trace per question.
  3. Computes the share of passed questions (a question passes if it meets every criterion that applies):
     overall, by type and by group. Logs it and fails if the overall share is below the threshold.
Dataset and scorers are created by prepare_experiment.py, from the notebook. The keys of inputs, outputs, tags and metrics
are the ones already stored in the experiment.

Runs on Databricks (serverless, mlflow>=3.1, databricks-sdk):
  python evaluate_responses.py --space-id <id> --threshold 0.8 --experiment <path> --dataset <table> --label "<round>"
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import time

import mlflow
from databricks.sdk import WorkspaceClient
from mlflow.genai.scorers import get_scorer

CRITERIA = ("cifras_correctas", "respuesta_completa", "comportamiento_esperado", "sin_inventar_cifras",
             "lenguaje_de_negocio", "indica_fecha_datos", "monedas_separadas", "sin_recomendaciones")
RETRYABLE = re.compile(r"429|503|TooManyRequests|RESOURCE_EXHAUSTED|RATE_LIMIT|TEMPORARILY_UNAVAILABLE|"
                          r"Temporarily Unavailable", re.I)
MAX_ROWS = 60  # rows of the Genie table stored in the trace (the scorers see them)

w = WorkspaceClient()
SPACE = {"id": None}
ROUND = {"label": "sin etiqueta"}


def group_of(caso: str) -> str:
    """Group of the case: "posicion_extremos_bogctg_2" -> "posicion"; "comp_..." -> "comportamiento"."""
    return "comportamiento" if caso.startswith("comp_") else caso.split("_")[0]


def api(method: str, path: str, body: dict | None = None, attempts: int = 6) -> dict:
    """REST call. Retries with growing waits only on request limits (429/503)."""
    for attempt in range(attempts):
        try:
            return w.api_client.do(method, path, body=body) or {}
        except Exception as e:  # noqa: BLE001
            if attempt == attempts - 1 or not RETRYABLE.search(f"{type(e).__name__} {e}"):
                raise
            wait = min(60, 5 * 2 ** attempt)
            print(f"  request limit on {path.split('?')[0]}: retry in {wait} s", flush=True)
            time.sleep(wait)
    return {}


# --- Agent version ------------------------------------------------------------
def space_version(space_id: str) -> tuple[str, dict]:
    """Name and parameters of the version, from the configuration of the space (without benchmarks)."""
    s = json.loads(api("GET", f"/api/2.0/genie/spaces/{space_id}?include_serialized_space=true")["serialized_space"])
    config = {k: v for k, v in s.items() if k != "benchmarks"}
    digest = hashlib.sha256(json.dumps(config, sort_keys=True, ensure_ascii=False).encode()).hexdigest()[:10]
    ins = s.get("instructions", {})
    return f"gen_rvn_faredata-{digest}", {
        "espacio": space_id,
        "huella_configuracion": digest,
        "consultas_ejemplo": str(len(ins.get("example_question_sqls", []))),
        "funciones_sql": str(len(ins.get("sql_functions", []))),
        "caracteres_instrucciones": str(sum(len("".join(t.get("content", []))) for t in ins.get("text_instructions", []))),
        "fuentes": ", ".join(m.get("identifier", "") for m in s.get("data_sources", {}).get("metric_views", [])),
    }


# --- Evaluated agent -----------------------------------------------------------------
@mlflow.trace(span_type="TOOL", name="genie.start_conversation")
def _start(pregunta: str) -> dict:
    m = api("POST", f"/api/2.0/genie/spaces/{SPACE['id']}/start-conversation", {"content": pregunta})
    return {"conversation_id": m["conversation_id"], "message_id": m["message_id"]}


@mlflow.trace(span_type="TOOL", name="genie.create_message")
def _continue(conversation: str, message: str) -> dict:
    m = api("POST", f"/api/2.0/genie/spaces/{SPACE['id']}/conversations/{conversation}/messages", {"content": message})
    return {"conversation_id": conversation, "message_id": m.get("message_id") or m["id"]}


@mlflow.trace(span_type="TOOL", name="genie.esperar_respuesta")
def _wait(base: str) -> dict:
    deadline = time.time() + 600
    while True:
        m = api("GET", base)
        if m.get("status") in ("COMPLETED", "FAILED", "CANCELLED", "QUERY_RESULT_EXPIRED") or time.time() > deadline:
            return m
        time.sleep(4)


@mlflow.trace(span_type="RETRIEVER", name="genie.resultado_sql")
def _query_result(base: str, attachment_id: str) -> dict:
    q = api("GET", f"{base}/attachments/{attachment_id}/query-result")
    st = q.get("statement_response", q)
    rows = (st.get("result") or {}).get("data_array") or []
    return {"columnas": [c["name"] for c in st.get("manifest", {}).get("schema", {}).get("columns", [])],
            "filas": rows[:MAX_ROWS], "total_filas": len(rows)}


@mlflow.trace(span_type="AGENT", name="genie")
def ask_genie(pregunta: str, caso: str, seguimientos: list | None = None) -> dict:
    """Asks the Genie space and returns text, SQL and table of the answer. Follow-ups go in the same
    conversation: returns the last answer and every turn. Argument names are the dataset input keys."""
    # Trace tags, to filter by round, group or case.
    mlflow.update_current_trace(tags={"ronda": ROUND["label"], "grupo": group_of(caso), "caso": caso,
                                      "tipo": "comportamiento" if caso.startswith("comp_") else "negocio"})
    ids = _start(pregunta)
    r = _read_answer(ids, caso)
    turns = [{"pregunta": pregunta, "texto": r["texto"], "sql": r["sql"]}]
    for message in seguimientos or []:
        ids = _continue(ids["conversation_id"], message)
        r = _read_answer(ids, caso)
        turns.append({"pregunta": message, "texto": r["texto"], "sql": r["sql"]})
    if seguimientos:
        r["turnos"] = turns
    return r


def _read_answer(ids: dict, caso: str) -> dict:
    base = f"/api/2.0/genie/spaces/{SPACE['id']}/conversations/{ids['conversation_id']}/messages/{ids['message_id']}"
    m = _wait(base)
    r = {"caso": caso, "estado": m.get("status"), "conversacion": ids["conversation_id"],
         "texto": "", "sql": None, "tabla": {"columnas": [], "filas": [], "total_filas": 0}}
    for a in m.get("attachments") or []:
        t = a.get("text")
        if t and t.get("purpose") != "FOLLOW_UP_QUESTION":
            r["texto"] = t.get("content", "")
        if a.get("query"):
            r["sql"] = a["query"].get("query")
            r["texto"] = r["texto"] or a["query"].get("description", "")
            try:
                r["tabla"] = _query_result(base, a["attachment_id"])
            except Exception as e:  # noqa: BLE001
                r["tabla"] = {"error": str(e)[:300]}
    return r


def evaluate(space_id: str, threshold: float, label: str,
            experiment: str, dataset: str, workers: int = 4, fail: bool = True) -> dict:
    """Runs an evaluation round and returns its summary. Used by the job and by the notebook."""
    min_pass = threshold / 100 if threshold > 1 else threshold
    SPACE["id"] = space_id
    ROUND["label"] = label

    mlflow.set_tracking_uri("databricks")
    active = mlflow.set_experiment(experiment)
    from mlflow.genai import datasets
    ds = datasets.get_dataset(name=dataset)
    scorers = [get_scorer(name=n, experiment_id=active.experiment_id) for n in CRITERIA]

    version_name, version_params = space_version(space_id)
    model = mlflow.set_active_model(name=version_name)
    mlflow.log_model_params(model_id=model.model_id, params=version_params)
    print(f"Agent version: {version_name}", flush=True)

    os.environ.setdefault("MLFLOW_GENAI_EVAL_MAX_WORKERS", str(workers))
    with mlflow.start_run(run_name=f"respuestas · {label}") as run:
        mlflow.set_tags({"ronda": label, "version_agente": version_name})
        mlflow.log_params({"espacio": space_id, "dataset": dataset, "umbral": min_pass,
                           "etiqueta": label, "version_agente": version_name})
        mlflow.genai.evaluate(data=ds, predict_fn=ask_genie, scorers=scorers, model_id=model.model_id)
        summary, questions = summarize(run.info.run_id)
        # Only percentages go to the Evaluation runs chart; counts are tags.
        mlflow.log_metrics({k: v for k, v in summary.items() if k.startswith("pct_")})
        mlflow.set_tags({k: str(int(v)) for k, v in summary.items() if not k.startswith("pct_")})
        if questions:
            # Tables of the run: one row per question, and the passed ones of each group.
            mlflow.log_table({k: [p[k] for p in questions] for k in questions[0]},
                             artifact_file="resumen_por_pregunta.json")
            groups = sorted({p["grupo"] for p in questions})
            mlflow.log_table({
                "grupo": groups,
                "preguntas": [sum(p["grupo"] == g for p in questions) for g in groups],
                "aprobadas": [sum(p["grupo"] == g and p["aprobada"] == "si" for p in questions) for g in groups],
            }, artifact_file="resumen_por_grupo.json")

    print("Summary:")
    for k, v in summary.items():
        print(f"  {k}: {v:.1f} %" if k.startswith("pct_") else f"  {k}: {int(v)}")
    general = summary.get("pct_aprobadas_general")
    result = {"run_id": run.info.run_id, "version_agente": version_name, "metricas": summary,
                 "preguntas": questions, "aprobado": general is not None and general >= min_pass * 100}
    if fail:
        if general is None:
            raise RuntimeError("The evaluation produced no grades")
        if not result["aprobado"]:
            raise RuntimeError(f"Passed questions ({general:.0f} %) are below the threshold {min_pass:.0%}")
    return result


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--space-id", required=True)
    ap.add_argument("--threshold", type=float, required=True, help="0.8 or 80")
    ap.add_argument("--experiment", required=True)
    ap.add_argument("--dataset", required=True)
    ap.add_argument("--label", default="sin etiqueta", help="what this round measures")
    ap.add_argument("--workers", type=int, default=4)
    a = ap.parse_args()
    evaluate(a.space_id, a.threshold, a.label, a.experiment, a.dataset, a.workers)


def summarize(run_id: str) -> tuple[dict, list[dict]]:
    """Summary of the run from the grades of each trace. A question passes if it meets every criterion
    that applies to it; grades with a scorer error are counted apart. Returns metrics and one row per question."""
    traces = mlflow.search_traces(run_id=run_id, return_type="list", max_results=1000)
    questions = []
    for t in traces:
        grades = {a.name: a.feedback.value for a in (t.info.assessments or [])
                   if a.name in CRITERIA and a.feedback is not None}
        try:
            entry = json.loads(t.data.request or "{}")
        except (TypeError, ValueError):
            entry = {}
        caso = entry.get("caso") or (t.info.tags or {}).get("caso", "")
        error = not grades or any(v is None for v in grades.values())
        passed = "error" if error else ("si" if all(str(v).lower() in ("yes", "true")
                                                       for v in grades.values()) else "no")
        row = {"caso": caso, "grupo": group_of(caso),
                "tipo": "comportamiento" if caso.startswith("comp_") else "negocio",
                "pregunta": entry.get("pregunta", ""), "aprobada": passed}
        for c in CRITERIA:
            v = grades.get(c)
            row[c] = "-" if c not in grades else ("error" if v is None else
                                                   ("si" if str(v).lower() in ("yes", "true") else "no"))
        questions.append(row)
    questions.sort(key=lambda p: p["caso"])

    # Percentages from 0 to 100 ("pct_"); counts go apart, as tags.
    m: dict[str, float] = {}
    graded = [p for p in questions if p["aprobada"] != "error"]

    def pct_passed(items):
        return round(100 * sum(p["aprobada"] == "si" for p in items) / len(items), 1)

    if graded:
        m["pct_aprobadas_general"] = pct_passed(graded)
    for kind in ("negocio", "comportamiento"):
        sub = [p for p in graded if p["tipo"] == kind]
        if sub:
            m[f"pct_aprobadas_{kind}"] = pct_passed(sub)
    for g in sorted({p["grupo"] for p in graded if p["tipo"] == "negocio"}):
        m[f"pct_aprobadas_{g}"] = pct_passed([p for p in graded if p["grupo"] == g])
    for c in CRITERIA:
        vals = [p[c] == "si" for p in questions if p[c] in ("si", "no")]
        if vals:
            m[f"pct_{c}"] = round(100 * sum(vals) / len(vals), 1)
    m["preguntas"] = float(len(questions))
    m["preguntas_aprobadas"] = float(sum(p["aprobada"] == "si" for p in questions))
    m["calificaciones_con_error"] = float(len(questions) - len(graded))
    return m, questions


if __name__ == "__main__":
    main()
