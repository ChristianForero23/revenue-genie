"""Runs read-only .sql files on the warehouse of the target and prints the results.

A file may hold several queries, each preceded by a line "-- @query <name>". Their variables are replaced.

Usage:
  python src/scripts/common/run_sql.py --target dev tests/data_validation/05_view_freshness.sql
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from common.client import Client, add_auth_argument  # noqa: E402
from common.config import load_variables, require  # noqa: E402
from common.rendering import render_file  # noqa: E402

SEPARATOR = re.compile(r"^--\s*@query\s+(\S+)\s*$", re.M)


def as_table(result: dict, max_rows: int = 200) -> str:
    rows = [[("NULL" if v is None else str(v)) for v in row] for row in result["rows"][:max_rows]]
    widths = [max([len(c)] + [len(r[i]) for r in rows]) for i, c in enumerate(result["columns"])]
    out = [" | ".join(v.ljust(w) for v, w in zip(line, widths)) for line in [result["columns"], *rows]]
    out.insert(1, "-+-".join("-" * w for w in widths))
    if len(result["rows"]) > max_rows:
        out.append(f"... {len(result['rows']) - max_rows} more rows")
    return "\n".join(out)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="+", type=Path)
    ap.add_argument("--target", required=True)
    ap.add_argument("--out", type=Path, help="folder for the results as JSON")
    add_auth_argument(ap)
    a = ap.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    variables = load_variables(a.target)
    warehouse, = require(variables, "wf_warehouse_id")
    client, errors = Client(a.profile), 0
    for file in a.files:
        text = render_file(file, variables)
        parts = SEPARATOR.split(text)
        for name, sql in list(zip(parts[1::2], parts[2::2])) or [(file.stem, text)]:
            print(f"\n=== {name}")
            try:
                result = client.execute(warehouse, sql.strip().rstrip(";"))
            except (RuntimeError, TimeoutError) as e:
                errors += 1
                print(f"ERROR: {e}")
                continue
            print(as_table(result))
            print(f"({len(result['rows'])} rows, {result['seconds']} s{', TRUNCATED' if result['truncated'] else ''})")
            if a.out:
                a.out.mkdir(parents=True, exist_ok=True)
                (a.out / f"{name}.json").write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
