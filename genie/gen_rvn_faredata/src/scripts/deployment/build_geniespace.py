"""Generates resources/gen_rvn_faredata.geniespace.yml, the definition of the Genie space (serialized_space v2).

The definition is a complex variable of the bundle, so the deployment replaces its ${var.wf_*}.

Sources (src/genie/):
  - base_space.json        sample questions, metric views, tables, column_configs, join_specs, sql_functions
  - instructions.md        text instructions (only one per space)
  - example_queries/*.sql  example queries, with header lines:
        -- question: <text>                       one or more
        -- guidance: <text>                       optional
        -- parameter: name | TYPE | description   optional, one per parameter
  - tests/benchmarks/genie_benchmarks.sql         benchmarks

Format rules: 32-character lowercase hexadecimal IDs, unique; lists sorted by id or identifier.
IDs come from the source text, so they are the same in every environment.

Usage:
  python src/scripts/deployment/build_geniespace.py          # generates the file
  python src/scripts/deployment/build_geniespace.py --check  # fails if it is out of date
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from common.benchmarks import read_blocks, sql_of  # noqa: E402
from common.config import PRODUCT_DIR  # noqa: E402
from common.rendering import read_routes, replace_tokens, route_tokens  # noqa: E402

GENIE_DIR = PRODUCT_DIR / "src" / "genie"
OUTPUT = PRODUCT_DIR / "resources" / "gen_rvn_faredata.geniespace.yml"
VARIABLE = "gen_rvn_faredata_space"
BENCHMARKS = PRODUCT_DIR / "tests" / "benchmarks" / "genie_benchmarks.sql"
HEADER = re.compile(r"^--\s*(question|guidance|parameter):\s*(.+?)\s*$")


def new_id(key: str) -> str:
    return hashlib.md5(key.encode("utf-8")).hexdigest()


def lines_of(text: str) -> list[str]:
    """Lines with their line break, as Genie exports them."""
    return (text.strip("\n") + "\n").splitlines(keepends=True)


def read_benchmarks() -> list[dict]:
    """Only blocks with SQL: Genie requires it. Behavior questions are evaluated with MLflow."""
    out = []
    for block in read_blocks(BENCHMARKS):
        if block["kind"] != "benchmark":
            continue
        sql = "\n".join(l for l in sql_of(block, comments=True).splitlines() if l.strip())
        out += [{"id": new_id(f"benchmark:{q}"), "question": [q],
                 "answer": [{"format": "SQL", "content": lines_of(sql)}]} for q in block["questions"]]
    return out


def read_example(path: Path) -> dict:
    questions, guidance, parameters, body = [], [], [], []
    in_header = True
    for line in path.read_text(encoding="utf-8").splitlines():
        m = HEADER.match(line) if in_header else None
        if not m:
            in_header = False
            body.append(line)
            continue
        key, value = m.groups()
        if key == "question":
            questions.append(value)
        elif key == "guidance":
            guidance.append(value)
        else:
            name, type_, description = (p.strip() for p in value.split("|", 2))
            parameters.append({"name": name, "type_hint": type_, "description": [description]})
    if not questions:
        raise ValueError(f"{path.name}: needs at least one '-- question:' line")
    sql = "\n".join(body)
    for p in parameters:
        if f":{p['name']}" not in sql:
            raise ValueError(f"{path.name}: parameter :{p['name']} is not in the SQL")
    example = {"id": new_id(f"example_sql:{path.stem}"), "question": questions, "sql": lines_of(sql)}
    if parameters:
        example["parameters"] = sorted(parameters, key=lambda p: p["name"])
    if guidance:
        example["usage_guidance"] = guidance
    return example


def data_source(item: dict) -> dict:
    out = {"identifier": item["identifier"]}
    if item.get("description"):
        out["description"] = [item["description"]]
    if item.get("column_configs"):
        out["column_configs"] = sorted(item["column_configs"], key=lambda c: c["column_name"])
    return out


def build() -> dict:
    base = json.loads((GENIE_DIR / "base_space.json").read_text(encoding="utf-8"))
    instructions = (GENIE_DIR / "instructions.md").read_text(encoding="utf-8")
    examples = [read_example(p) for p in sorted((GENIE_DIR / "example_queries").glob("*.sql"))]
    samples = [{"id": new_id(f"sample_question:{q}"), "question": [q]} for q in base["sample_questions"]]

    def by_id(items):
        return sorted(items, key=lambda x: x["id"])

    def sources(key):
        return sorted((data_source(x) for x in base.get(key, [])), key=lambda x: x["identifier"])

    space = {
        "version": 2,
        "config": {"sample_questions": by_id(samples)},
        "data_sources": {"metric_views": sources("metric_views"), "tables": sources("tables")},
        "instructions": {
            "text_instructions": [{"id": new_id("text_instructions:principal"), "content": lines_of(instructions)}],
            "example_question_sqls": by_id(examples),
            "sql_functions": by_id({"id": new_id(f"sql_function:{f}"), "identifier": f}
                                   for f in base.get("sql_functions", [])),
            "join_specs": by_id({"id": new_id(f"join_spec:{j['key']}"), **{k: v for k, v in j.items() if k != "key"}}
                                for j in base.get("join_specs", [])),
        },
        "benchmarks": {"questions": by_id(read_benchmarks())},
    }
    for j in space["instructions"]["join_specs"]:
        if len(j["sql"]) != 2 or not j["sql"][1].startswith("--rt="):
            raise ValueError("join_spec: sql must hold the condition and the --rt=...-- annotation")
    ids = [x["id"] for group in (samples, *space["instructions"].values(), space["benchmarks"]["questions"]) for x in group]
    if len(ids) != len(set(ids)):
        raise ValueError("Duplicated IDs: check sample questions, examples, instructions or benchmarks")
    return space


def space_for(variables: dict[str, str]) -> dict:
    """Definition with the values of an environment."""
    text = replace_tokens(json.dumps(build(), ensure_ascii=False), {**variables, **route_tokens(read_routes())})
    return json.loads(text)


def content() -> str:
    import yaml  # PyYAML
    text = json.dumps(build(), ensure_ascii=False)
    for name, value in route_tokens(read_routes()).items():
        text = text.replace("${%s}" % name, value)
    text = re.sub(r"\$\{(wf_\w+)\}", r"${var.\1}", text)
    definition = {"variables": {VARIABLE: {"description": "Definition of the Genie space", "type": "complex",
                                           "default": json.loads(text)}}}
    return ("# Generated by src/scripts/deployment/build_geniespace.py from src/genie: do not edit.\n"
            + yaml.safe_dump(definition, allow_unicode=True, sort_keys=False, width=100000))


def main() -> int:
    if "--check" in sys.argv:
        if not OUTPUT.exists() or OUTPUT.read_text(encoding="utf-8") != content():
            print(f"{OUTPUT.name} is out of date: run build_geniespace.py", file=sys.stderr)
            return 1
        print(f"{OUTPUT.name} is up to date")
        return 0
    OUTPUT.write_text(content(), encoding="utf-8", newline="\n")
    print(f"Generated {OUTPUT.relative_to(PRODUCT_DIR).as_posix()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
