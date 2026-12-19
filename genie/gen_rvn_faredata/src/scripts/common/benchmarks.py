"""Parser of tests/benchmarks/genie_benchmarks.sql (the format is described in its header)."""
from __future__ import annotations

import re
from pathlib import Path

from common.rendering import render_file

BLOCK = re.compile(r"^--\s*@(benchmark|behavior|excluded)\s+(\S+)\s*$", re.M)


def read_blocks(path: Path, variables: dict[str, str] | None = None) -> list[dict]:
    """Blocks with kind, id, questions, followups, expected and lines (SQL and its comments).
    With variables, they are replaced in the whole file."""
    text = path.read_text(encoding="utf-8") if variables is None else render_file(path, variables)
    parts = BLOCK.split(text)
    blocks = []
    for kind, id_, text in zip(parts[1::3], parts[2::3], parts[3::3]):
        block = {"kind": kind, "id": id_, "questions": [], "followups": [], "expected": None, "lines": []}
        for line in text.strip("\n").splitlines():
            m = re.match(r"^--\s*(question|followup|expected):\s*(.+?)\s*$", line)
            if m and m.group(1) == "expected":
                block["expected"] = m.group(2)
            elif m:
                block[m.group(1) + "s"].append(m.group(2))
            else:
                block["lines"].append(line)
        if kind != "excluded":
            if not block["questions"]:
                raise ValueError(f"Block {id_} needs at least one question")
            if kind == "behavior" and not block["expected"]:
                raise ValueError(f"Block {id_} needs an expected behavior")
            if kind == "benchmark" and not sql_of(block):
                raise ValueError(f"Block {id_} needs its reference SQL")
        blocks.append(block)
    return blocks


def sql_of(block: dict, comments: bool = False) -> str:
    lines = block["lines"] if comments else [l for l in block["lines"] if not l.startswith("--")]
    return "\n".join(lines).strip()
