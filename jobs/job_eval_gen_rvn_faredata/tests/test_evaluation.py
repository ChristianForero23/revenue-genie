"""Checks that do not connect to Databricks. Usage: python -m pytest tests (from job_eval_gen_rvn_faredata)"""
import ast
import re
import sys
from pathlib import Path

import pytest
import yaml

JOB = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(JOB / "src"))
from evaluation import prepare_experiment, settings  # noqa: E402

BUNDLE = yaml.safe_load((JOB / "databricks.yml").read_text(encoding="utf-8"))


def own_files():
    for p in sorted(JOB.rglob("*")):
        if p.suffix in {".py", ".yml", ".md"} and "__pycache__" not in p.parts and ".databricks" not in p.parts:
            yield p


def test_code_does_not_read_other_folders():
    code = [p for p in own_files() if p.suffix in {".py", ".yml"} and p != Path(__file__).resolve()]
    found = [p.name for p in code if re.search(r"\.\./\.\./|gen_rvn_faredata/(src|tests)/|\bsync:", p.read_text(encoding="utf-8"))]
    assert not found, found


def test_job_files_exist_and_variables_are_declared():
    for p in (JOB / "resources").glob("*.yml"):
        text = p.read_text(encoding="utf-8")
        assert set(re.findall(r"\$\{var\.(\w+)\}", text)) <= set(BUNDLE["variables"]), p
        for ref in re.findall(r"python_file: (\S+)", text):
            path = (p.parent / ref).resolve()
            assert path.is_file() and JOB in path.parents, ref


def test_every_target_declares_the_variables_without_default():
    needed = {k for k, v in BUNDLE["variables"].items() if "default" not in v}
    for name, target in BUNDLE["targets"].items():
        assert needed <= set(target["variables"]), name


def test_settings_of_dev_are_complete():
    values = settings.load("dev", required=tuple(v for v in BUNDLE["variables"] if v != "wf_run_as_sp"))
    assert values["wf_eval_questions"].endswith(".eval_gen_rvn_faredata_preguntas")


def test_settings_stop_when_a_value_is_missing():
    with pytest.raises(ValueError):
        settings.load("prd", required=("wf_genie_space_id",))


def test_scorers_render_without_tokens():
    text = prepare_experiment.render_scorers(settings.load("dev"))
    assert "${" not in text
    ast.parse(text)


def test_records_follow_the_contract_with_the_scorers():
    rows = [
        {"orden": 1, "caso": "a_1", "pregunta": "p", "seguimientos": [], "tipo": "benchmark", "bloque": "a",
         "sql_referencia": "SELECT 1", "guidelines": ["g"], "esperado": None},
        {"orden": 2, "caso": "comp_b", "pregunta": "q", "seguimientos": ["s"], "tipo": "comportamiento",
         "bloque": "comp_b", "sql_referencia": None, "guidelines": [], "esperado": "e"},
    ]
    assert prepare_experiment.records_of(rows) == [
        {"inputs": {"pregunta": "p", "caso": "a_1"},
         "expectations": {"tipo": "benchmark", "bloque": "a", "sql_referencia": "SELECT 1", "guidelines": ["g"]}},
        {"inputs": {"pregunta": "q", "caso": "comp_b", "seguimientos": ["s"]},
         "expectations": {"tipo": "comportamiento", "bloque": "comp_b", "esperado": "e"}},
    ]


def test_python_files_compile():
    for p in own_files():
        if p.suffix == ".py":
            ast.parse(p.read_text(encoding="utf-8"))
