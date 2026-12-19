"""Evaluation questions of the space, published as a Unity Catalog table (wf_eval_questions).

The table is the contract with the evaluation (ba_rvn/jobs/job_eval_gen_rvn_faredata): it reads only this table, never these files.
One row per question, already rendered (routes and catalog replaced), in the order of genie_benchmarks.sql:

  orden, caso, pregunta, seguimientos, tipo, bloque, sql_referencia, guidelines, esperado

Sources: tests/benchmarks/genie_benchmarks.sql (questions, reference SQL, expected behavior) and
tests/benchmarks/guidelines.py (what each answer must contain).
"""
from __future__ import annotations

import importlib.util
from functools import lru_cache

from common.benchmarks import read_blocks, sql_of
from common.config import PRODUCT_DIR, require

BENCHMARKS = PRODUCT_DIR / "tests" / "benchmarks" / "genie_benchmarks.sql"
GUIDELINES = PRODUCT_DIR / "tests" / "benchmarks" / "guidelines.py"
COLUMNS = {
    "orden": "INT", "caso": "STRING", "pregunta": "STRING", "seguimientos": "ARRAY<STRING>", "tipo": "STRING",
    "bloque": "STRING", "sql_referencia": "STRING", "guidelines": "ARRAY<STRING>", "esperado": "STRING",
}
# Value of "tipo" for each kind of block.
KIND_LABEL = {"benchmark": "benchmark", "behavior": "comportamiento"}
COMMENT = ("Evaluation questions of the Genie space gen_rvn_faredata. Published by the deployment of the space "
           "and read by the answer evaluation. Do not edit: it is replaced on every deployment.")


@lru_cache(maxsize=1)
def _guidelines():
    spec = importlib.util.spec_from_file_location("benchmark_guidelines", GUIDELINES)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def guidelines_of(block_id: str) -> list[str] | None:
    return _guidelines().guidelines_of(block_id)


def read_rows(variables: dict[str, str]) -> list[dict]:
    """One row per question, with every column of COLUMNS."""
    rows = []
    for block in read_blocks(BENCHMARKS, variables):
        if block["kind"] == "excluded":
            continue
        sql = sql_of(block) or None
        guidelines = guidelines_of(block["id"]) if sql else []
        if sql and not guidelines:
            raise ValueError(f"Block {block['id']} has no guidelines")
        for i, question in enumerate(block["questions"], 1):
            rows.append({
                "orden": len(rows) + 1,
                "caso": f"{block['id']}_{i}" if len(block["questions"]) > 1 else block["id"],
                "pregunta": question, "seguimientos": block["followups"], "tipo": KIND_LABEL[block["kind"]],
                "bloque": block["id"], "sql_referencia": sql, "guidelines": guidelines,
                "esperado": block["expected"],
            })
    return rows


def literal(value) -> str:
    if value is None:
        return "NULL"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, list):
        return f"array({', '.join(map(literal, value))})" if value else "CAST(array() AS ARRAY<STRING>)"
    return "'" + value.replace("\\", "\\\\").replace("'", "\\'").replace("\n", "\\n") + "'"


def statements(variables: dict[str, str]) -> list[str]:
    """Replaces the table: CREATE OR REPLACE and one INSERT with every row."""
    table, = require(variables, "wf_eval_questions")
    rows = read_rows(variables)
    columns = ",\n".join(f"  {name} {kind}" for name, kind in COLUMNS.items())
    values = ",\n".join("  (" + ", ".join(literal(r[c]) for c in COLUMNS) + ")" for r in rows)
    return [f"CREATE OR REPLACE TABLE {table} (\n{columns}\n)\nCOMMENT {literal(COMMENT)}",
            f"INSERT INTO {table} ({', '.join(COLUMNS)}) VALUES\n{values}"]
