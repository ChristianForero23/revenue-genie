"""Checks that do not connect to Databricks. Usage: python -m pytest tests/unit (from gen_rvn_faredata)"""
import ast
import json
import re
import sys
from pathlib import Path

import pytest
import yaml

PRODUCT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PRODUCT / "src" / "scripts"))
from common import benchmarks, config, rendering  # noqa: E402
from deployment import build_geniespace, deploy_objects, questions  # noqa: E402

TEXT = {".sql", ".py", ".md", ".json", ".yml", ".csv"}
BUNDLE = yaml.safe_load((PRODUCT / "databricks.yml").read_text(encoding="utf-8"))


def source_files():
    """Everything except the documentation and the tests of this folder."""
    for folder in ("src", "resources", "tests"):
        for p in sorted((PRODUCT / folder).rglob("*")):
            if p.suffix in TEXT and "__pycache__" not in p.parts and "unit" not in p.parts:
                yield p


def rendered_files():
    """Sources whose variables are replaced in memory."""
    yield from (PRODUCT / "src" / "sql").rglob("*.sql")
    yield from (PRODUCT / "tests").rglob("*.sql")


@pytest.fixture(scope="module")
def variables():
    """dev, with the groups filled in."""
    v = config.load_variables("dev")
    return {**v, "wf_group_analysts": "analysts", "wf_group_authors": "authors"}


def environment_values():
    values = set()
    for target in BUNDLE["targets"].values():
        values |= {str(v) for k, v in target.get("variables", {}).items() if "threshold" not in k}
        values.add(str((target.get("workspace") or {}).get("host", "")))
    for spec in BUNDLE["variables"].values():
        if spec.get("default") and "${" not in spec["default"]:
            values.add(str(spec["default"]))
    return {v for v in values if len(v) > 3 and v != config.UNDEFINED}


def test_no_environment_value_is_hardcoded():
    values = environment_values() | {"tailspin-rvn", "ambassador_class.vis", "@tailspin.com"}
    found = [f"{p.name}: {v}" for p in source_files()
             for v in values if v in p.read_text(encoding="utf-8")]
    assert not found, found


def test_no_use_case_codes():
    found = [str(p) for p in source_files() if re.search(r"\bcu0\d", p.read_text(encoding="utf-8") + p.name, re.I)]
    assert not found, found


def test_tokens_and_bundle_references_are_declared():
    tokens = set(rendering.route_tokens(rendering.read_routes())) | set(BUNDLE["variables"])
    for p in rendered_files():
        assert set(rendering.TOKEN.findall(p.read_text(encoding="utf-8"))) <= tokens, p
    declared = set(BUNDLE["variables"]) | {build_geniespace.VARIABLE}
    for p in (PRODUCT / "resources").glob("*.yml"):
        text = p.read_text(encoding="utf-8")
        yaml.safe_load(text)
        assert set(re.findall(r"\$\{var\.(\w+)\}", text)) <= declared, p


def test_predeploy_runs_every_step():
    command = BUNDLE["experimental"]["scripts"]["predeploy"].split()
    assert (PRODUCT / command[1]).is_file() and command[2:] == ["--target", "${bundle.target}"]


def test_every_target_declares_the_variables_without_default():
    needed = {k for k, v in BUNDLE["variables"].items() if "default" not in v}
    for name, target in BUNDLE["targets"].items():
        assert needed <= set(target["variables"]), name


def test_render_leaves_no_tokens(variables):
    for p in rendered_files():
        assert "${" not in rendering.render_file(p, variables), p


def test_undefined_values_stop_the_deployment():
    with pytest.raises(config.MissingVariables):
        deploy_objects.plan_of(list(deploy_objects.STEPS), config.load_variables("prd"))


def test_another_catalog_only_needs_variables(variables):
    other = {**variables, "wf_catalog_semantic": "other_cat", "wf_schema_semantic": "other_sch",
             "wf_catalog_gold": "other_gold", "wf_warehouse_id": "other_wh"}
    text = "".join(rendering.render_file(p, other) for p in rendered_files())
    text += json.dumps(build_geniespace.space_for(other), ensure_ascii=False)
    for old in ("ambassador_class", "gld_ba_rvn_prd", "1dced1ebab06893a"):
        assert old not in text
    assert "other_cat.other_sch.fn_rvn_tarifa_promedio" in text


def test_space_definition_is_up_to_date(variables):
    assert build_geniespace.OUTPUT.read_text(encoding="utf-8") == build_geniespace.content()
    assert len(build_geniespace.space_for(variables)["benchmarks"]["questions"]) == 37


def test_routes_produce_both_config_tables():
    t = rendering.route_tokens(rendering.read_routes())
    n = int(t["routes_count"])
    assert t["routes_thresholds_values"].count("\n") == t["routes_regions_values"].count("\n") == n - 1


def test_functions_and_grants_match():
    def names(pattern, files):
        return {m for p in files for m in re.findall(pattern, p.read_text(encoding="utf-8"))}

    created = names(r"CREATE OR REPLACE FUNCTION \S+\.(fn_\w+)", (PRODUCT / "src/sql/functions").rglob("*.sql"))
    granted = names(r"ON FUNCTION \S+\.(fn_\w+)", (PRODUCT / "src/sql/grants").glob("*.sql"))
    certified = names(r"\.(fn_\w+)", [PRODUCT / "src/genie/base_space.json"])
    business = names(r"CREATE OR REPLACE FUNCTION \S+\.(fn_\w+)", (PRODUCT / "src/sql/functions/business").glob("*.sql"))
    assert created == granted and certified == business


def test_statements_are_split_correctly(variables):
    expected = {"config": 2, "materialized_views": 1, "metric_views": 1, "helpers": 1, "business": 1}
    for p in (PRODUCT / "src" / "sql").rglob("*.sql"):
        found = deploy_objects.statements(rendering.render_file(p, variables))
        if p.parent.name in expected:
            assert len(found) == expected[p.parent.name], p
        for s in found:
            first = next(l for l in s.splitlines() if l.strip() and not l.startswith("--"))
            assert first.startswith(("CREATE OR REPLACE", "INSERT INTO", "GRANT")), (p, first)


def test_grants_file_has_one_statement_per_object():
    text = (PRODUCT / "src/sql/grants/grants.sql").read_text(encoding="utf-8")
    assert len(deploy_objects.statements(text)) == 16


def test_no_tokens_in_sql_comments():
    for p in (PRODUCT / "src" / "sql").rglob("*.sql"):
        assert not re.search(r"^--.*\$\{", p.read_text(encoding="utf-8"), re.M), p


def test_statement_order_respects_dependencies():
    order, seen = [p for s in ("config", "materialized_view", "metric_view", "functions")
                   for p in deploy_objects.files_of(s)], set()
    known = {m for p in order for m in re.findall(r"CREATE OR REPLACE [A-Z ]+? (\S+?)[\s(]", p.read_text(encoding="utf-8"))}
    for p in order:
        text = "\n".join(l for l in p.read_text(encoding="utf-8").splitlines() if not l.startswith("--"))
        created = set(re.findall(r"CREATE OR REPLACE [A-Z ]+? (\S+?)[\s(]", text))
        used = {k for k in known if re.search(re.escape(k) + r"\b", text)}
        assert used - created <= seen, (p.name, used - created - seen)
        seen |= created


def test_every_benchmark_has_guidelines():
    blocks = benchmarks.read_blocks(build_geniespace.BENCHMARKS)
    assert all(questions.guidelines_of(b["id"]) for b in blocks if b["kind"] == "benchmark")
    assert len({b["id"] for b in blocks}) == len(blocks)


def test_questions_table_follows_the_contract(variables):
    rows = questions.read_rows(variables)
    assert len(rows) == 54 and len({r["caso"] for r in rows}) == 54
    assert all(list(r) == list(questions.COLUMNS) for r in rows)
    assert [r["orden"] for r in rows] == list(range(1, 55))
    assert all(bool(r["sql_referencia"]) == bool(r["guidelines"]) for r in rows)
    assert all(r["sql_referencia"] or r["esperado"] for r in rows)
    assert "${" not in json.dumps(rows, ensure_ascii=False)


def test_questions_table_statements(variables):
    create, insert = questions.statements(variables)
    table = "ambassador_class.vis.eval_gen_rvn_faredata_preguntas"
    assert create.startswith(f"CREATE OR REPLACE TABLE {table} (")
    assert insert.startswith(f"INSERT INTO {table} (") and insert.count("\n  (") == 54
    assert questions.literal("it's a\\b\nc") == r"'it\'s a\\b\nc'"
    assert questions.literal([]) == "CAST(array() AS ARRAY<STRING>)"


def test_python_files_compile():
    for p in source_files():
        if p.suffix == ".py":
            ast.parse(p.read_text(encoding="utf-8"))
