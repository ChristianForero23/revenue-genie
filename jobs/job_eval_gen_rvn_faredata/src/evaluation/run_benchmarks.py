"""Runs the benchmarks of the Genie space and fails if the accuracy is below the threshold.

Evaluates only the benchmarks with reference SQL and waits for the grades. Answers to be reviewed do
not count as correct until someone grades them in the Benchmarks tab; afterwards, --eval-run <id>
computes the result again without launching another evaluation.

Usage:
  Job:    run_benchmarks.py --space-id <id> --threshold 0.8
  Local:  python src/evaluation/run_benchmarks.py --space-id <id> --threshold 0.8 --out result.json
          (authentication of databricks-sdk, for example DATABRICKS_CONFIG_PROFILE)
The threshold accepts a fraction (0.8) or a percentage (80).
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

from databricks.sdk import WorkspaceClient

FINAL_STATES = {"DONE", "EVALUATION_FAILED", "EVALUATION_CANCELLED", "EVALUATION_TIMEOUT"}


class Client:
    """REST calls with databricks-sdk."""

    def __init__(self):
        self.w = WorkspaceClient()

    def call(self, method: str, path: str, body: dict | None = None, params: dict | None = None) -> dict:
        return self.w.api_client.do(method, path, body=body, query=params) or {}


def benchmark_ids(client: Client, space_id: str) -> list[str]:
    r = client.call("GET", f"/api/2.0/genie/spaces/{space_id}", params={"include_serialized_space": "true"})
    questions = json.loads(r["serialized_space"]).get("benchmarks", {}).get("questions", [])
    return sorted(q["id"] for q in questions if q.get("answer"))


def read_results(client: Client, base: str) -> list[dict]:
    """Every page of results, with the grade of each question."""
    rows, token = [], None
    while True:
        page = client.call("GET", f"{base}/results", params={"page_token": token} if token else None)
        for e in page.get("eval_results", []):
            d = client.call("GET", f"{base}/results/{e['result_id']}")
            # The API returns the manual review as an object with its grade, or as a boolean meaning
            # that "assessment" already is the reviewed grade.
            manual = d.get("manual_assessment")
            manual_grade = manual.get("assessment") if isinstance(manual, dict) else \
                (None if isinstance(manual, bool) else manual)
            rows.append({"id": e.get("benchmark_question_id"), "question": e.get("question", ""),
                         "grade": manual_grade or d.get("assessment") or "NOT_GRADED",
                         "automatic_grade": d.get("assessment"), "reviewed": bool(manual),
                         "reasons": d.get("assessment_reasons") or []})
        token = page.get("next_page_token")
        if not token:
            return rows


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--space-id", required=True)
    ap.add_argument("--threshold", required=True, type=float)
    ap.add_argument("--timeout-min", type=float, default=30)
    ap.add_argument("--out", type=Path, help="JSON file with the result")
    ap.add_argument("--eval-run", help="id of a finished evaluation, to grade it again")
    a = ap.parse_args()
    space_id = a.space_id
    threshold = a.threshold / 100 if a.threshold > 1 else a.threshold

    client = Client()
    ids = benchmark_ids(client, space_id)
    if not ids:
        print("The space has no benchmarks with reference SQL", file=sys.stderr)
        return 1
    runs = f"/api/2.0/genie/spaces/{space_id}/eval-runs"
    if a.eval_run:
        run_id = a.eval_run
        run = client.call("GET", f"{runs}/{run_id}")
    else:
        run = client.call("POST", runs, {"benchmark_question_ids": ids})
        run_id = run["eval_run_id"]
    print(f"Evaluation {run_id}: {len(ids)} benchmarks", flush=True)

    deadline = time.time() + a.timeout_min * 60
    while run.get("eval_run_status") not in FINAL_STATES and time.time() < deadline:
        time.sleep(20)
        run = client.call("GET", f"{runs}/{run_id}")
        print(f"  {run.get('eval_run_status')}: {run.get('num_done', 0)}/{run.get('num_questions', 0)}", flush=True)

    status = run.get("eval_run_status")
    rows = read_results(client, f"{runs}/{run_id}") if status == "DONE" else []
    correct = sum(r["grade"] == "GOOD" for r in rows)
    accuracy = correct / len(ids)
    to_review = sum(r["grade"] == "NEEDS_REVIEW" for r in rows)
    result = {"space": space_id, "eval_run": run_id, "status": status, "correct": correct, "total": len(ids),
              "accuracy": round(accuracy, 4), "threshold": threshold,
              "passed": status == "DONE" and accuracy >= threshold, "to_review": to_review,
              "incorrect": sum(r["grade"] == "BAD" for r in rows), "results": rows}
    for r in sorted(rows, key=lambda x: x["grade"]):
        if r["grade"] != "GOOD":
            print(f"  {r['grade']:<12} {r['question'][:110]}")
    print(f"Result: {correct}/{len(ids)} correct ({accuracy:.0%}); threshold {threshold:.0%}; status {status}")
    if to_review:
        print(f"{to_review} questions to review in the Benchmarks tab; then run again with --eval-run {run_id}")
    if a.out:
        a.out.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    # An exception, and not only an exit code, marks the job task as failed.
    if main() != 0:
        raise RuntimeError("The Genie benchmarks did not reach the threshold")
