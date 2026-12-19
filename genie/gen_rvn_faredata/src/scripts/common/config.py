"""Reads the variables of a target from databricks.yml, the only place that holds environment values.

A value equal to TO_BE_DEFINED counts as missing: whoever needs it must stop and name it.
"""
from __future__ import annotations

import re
from pathlib import Path

PRODUCT_DIR = Path(__file__).resolve().parents[3]
BUNDLE_DIR = PRODUCT_DIR
UNDEFINED = "TO_BE_DEFINED"
REFERENCE = re.compile(r"\$\{var\.(\w+)\}")


class MissingVariables(Exception):
    def __init__(self, names):
        self.names = sorted(set(names))
        super().__init__("Variables without a value in databricks.yml: " + ", ".join(self.names))


def load_variables(target: str, bundle_file: Path | None = None) -> dict[str, str]:
    """Variables of the target with their references resolved. Undefined ones keep TO_BE_DEFINED."""
    import yaml  # PyYAML, only needed where the bundle is read

    bundle = yaml.safe_load((bundle_file or BUNDLE_DIR / "databricks.yml").read_text(encoding="utf-8"))
    if target not in bundle["targets"]:
        raise SystemExit(f"Unknown target '{target}'. Available: {', '.join(bundle['targets'])}")
    overrides = bundle["targets"][target].get("variables") or {}
    unknown = set(overrides) - set(bundle["variables"])
    if unknown:
        raise SystemExit("Variables not declared in databricks.yml: " + ", ".join(sorted(unknown)))
    raw = {name: str(overrides.get(name, (spec or {}).get("default", UNDEFINED)))
           for name, spec in bundle["variables"].items()}

    def resolve(name: str, seen: tuple = ()) -> str:
        if name in seen:
            raise SystemExit("Circular reference between variables: " + " -> ".join(seen + (name,)))
        if name not in raw:
            raise MissingVariables([name])
        value = REFERENCE.sub(lambda m: resolve(m.group(1), seen + (name,)), raw[name])
        return UNDEFINED if UNDEFINED in value else value

    return {name: resolve(name) for name in raw}


def require(variables: dict[str, str], *names: str) -> list[str]:
    missing = [n for n in names if variables.get(n, UNDEFINED) == UNDEFINED]
    if missing:
        raise MissingVariables(missing)
    return [variables[n] for n in names]


