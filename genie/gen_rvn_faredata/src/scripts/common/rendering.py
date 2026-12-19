"""Replaces the variables of a source file in memory.

${wf_*} are environment values (databricks.yml) and ${routes_*} come from src/sql/config/routes.csv.
Asset Bundles only replaces variables in its YAML files, not inside .sql or .py.
"""
from __future__ import annotations

import csv
import re
from pathlib import Path

from common.config import PRODUCT_DIR, UNDEFINED, MissingVariables

TOKEN = re.compile(r"\$\{((?:wf|routes)_\w+)\}")
ROUTES = PRODUCT_DIR / "src" / "sql" / "config" / "routes.csv"


def read_routes(path: Path = ROUTES) -> list[dict]:
    with path.open(encoding="utf-8", newline="") as f:
        routes = list(csv.DictReader(f))
    codes = [r["origin"] + r["destination"] for r in routes]
    if len(codes) != len(set(codes)):
        raise ValueError("routes.csv: repeated route")
    for r in routes:
        if not re.fullmatch(r"[A-Z]{6}", r["origin"] + r["destination"]):
            raise ValueError(f"routes.csv: invalid airport in {r}")
        if (r["management"] == "DOMESTIC") != (r["domestic"] == "true"):
            raise ValueError(f"routes.csv: domestic does not match management in {r}")
        for k in ("competitiveness_threshold", "protection_threshold"):
            if not 0 < float(r[k]) < 1:
                raise ValueError(f"routes.csv: {k} out of range in {r}")
    return routes


def route_tokens(routes: list[dict]) -> dict[str, str]:
    def q(value: str) -> str:
        return "'" + value.replace("'", "''") + "'"

    names = [f"{r['origin']}-{r['destination']}" for r in routes]
    return {
        "routes_count": str(len(routes)),
        "routes_text": ", ".join(names[:-1]) + " and " + names[-1],
        "routes_thresholds_values": ",\n".join(
            f"  ({q(r['origin'] + r['destination'])}, {r['domestic']}, "
            f"{r['competitiveness_threshold']}, {r['protection_threshold']})" for r in routes),
        "routes_regions_values": ",\n".join(
            "  (" + ", ".join(q(r[k]) for k in ("origin", "destination", "origin_region", "destination_region",
                                                "management")) + ")"
            for r in sorted(routes, key=lambda r: (r["origin"], r["destination"]))),
    }


def replace_tokens(text: str, values: dict[str, str]) -> str:
    missing = [t for t in TOKEN.findall(text) if values.get(t, UNDEFINED) == UNDEFINED]
    if missing:
        raise MissingVariables(missing)
    return TOKEN.sub(lambda m: values[m.group(1)], text)


def render_file(path: Path, variables: dict[str, str]) -> str:
    """Text of the file with its variables replaced. Raises MissingVariables if one has no value."""
    return replace_tokens(path.read_text(encoding="utf-8"), {**variables, **route_tokens(read_routes())})
