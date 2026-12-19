"""Variables of a target of databricks.yml of this job, for the notebook (the job receives them as parameters).

A value equal to TO_BE_DEFINED counts as missing.
"""
from __future__ import annotations

import re
from pathlib import Path

BUNDLE = Path(__file__).resolve().parents[2] / "databricks.yml"
UNDEFINED = "TO_BE_DEFINED"
REFERENCE = re.compile(r"\$\{var\.(\w+)\}")


def load(target: str, required: tuple[str, ...] = ()) -> dict[str, str]:
    import yaml

    bundle = yaml.safe_load(BUNDLE.read_text(encoding="utf-8"))
    if target not in bundle["targets"]:
        raise ValueError(f"Unknown target '{target}'. Available: {', '.join(bundle['targets'])}")
    overrides = bundle["targets"][target].get("variables") or {}
    values = {name: str(overrides.get(name, (spec or {}).get("default", UNDEFINED)))
              for name, spec in bundle["variables"].items()}
    for _ in values:  # resolves references between variables
        values = {k: REFERENCE.sub(lambda m: values.get(m.group(1), UNDEFINED), v) for k, v in values.items()}
    missing = [n for n in required if UNDEFINED in values.get(n, UNDEFINED)]
    if missing:
        raise ValueError(f"Variables without a value in {BUNDLE.name} ({target}): " + ", ".join(missing))
    return values
