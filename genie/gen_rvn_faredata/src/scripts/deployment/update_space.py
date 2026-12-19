"""Applies the definition of a target to an existing Genie space and checks that it was applied.

Local use only. In the pipeline the space is written only by `databricks bundle deploy`, so this
script refuses to update when it detects CI and only allows --verify-only there. Locally, use it
while the space is not bound to the bundle.

Usage:
  python src/scripts/deployment/update_space.py --target dev --verify-only   # only compares
  python src/scripts/deployment/update_space.py --target dev                 # updates and compares
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from common.client import Client, add_auth_argument  # noqa: E402
from common.config import load_variables, require  # noqa: E402
from deployment.build_geniespace import space_for  # noqa: E402


def summary(space: dict) -> dict:
    """Compared parts. Genie may reorder lists, so they are compared by content and sorted."""
    ins, sources = space.get("instructions", {}), space.get("data_sources", {})

    def text(x):
        return "".join(x).strip()

    return {
        "instructions": text(c for t in ins.get("text_instructions", []) for c in t.get("content", [])),
        "sample_questions": sorted(text(q["question"]) for q in space.get("config", {}).get("sample_questions", [])),
        "example_queries": sorted(text(e["question"]) + text(e["sql"]) for e in ins.get("example_question_sqls", [])),
        "functions": sorted(f.get("identifier", "") for f in ins.get("sql_functions", [])),
        # Genie returns the metric views inside "tables": all the sources are compared together.
        "data_sources": sorted(x.get("identifier", "") for k in ("metric_views", "tables") for x in sources.get(k, [])),
        "benchmarks": sorted(text(b["question"]) + text(c for a in b.get("answer", []) for c in a["content"])
                             for b in space.get("benchmarks", {}).get("questions", [])),
    }


def running_in_ci() -> bool:
    """Azure Pipelines sets TF_BUILD. CI covers other runners."""
    return any(os.environ.get(v, "").lower() in ("true", "1") for v in ("TF_BUILD", "CI"))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--target", required=True)
    ap.add_argument("--verify-only", action="store_true")
    add_auth_argument(ap)
    a = ap.parse_args()
    if running_in_ci() and not a.verify_only:
        print("In CI the space is written only by 'databricks bundle deploy'. Use --verify-only.",
              file=sys.stderr)
        return 2
    variables = load_variables(a.target)
    space_id, = require(variables, "wf_genie_space_id")
    content = json.dumps(space_for(variables), ensure_ascii=False)
    client, url = Client(a.profile), f"/api/2.0/genie/spaces/{space_id}"
    if not a.verify_only:
        client.call("PATCH", url, {"serialized_space": content})
        print(f"Space {space_id} updated")
    remote = client.call("GET", url, params={"include_serialized_space": "true"})
    local, remote = summary(json.loads(content)), summary(json.loads(remote["serialized_space"]))
    different = [k for k in local if local[k] != remote[k]]
    for k in local:
        size = len(local[k]) if isinstance(local[k], list) else f"{len(local[k])} characters"
        print(f"  {'DIF' if k in different else 'OK '} {k}: {size}")
    if different:
        print("The space differs from the local definition in: " + ", ".join(different), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
