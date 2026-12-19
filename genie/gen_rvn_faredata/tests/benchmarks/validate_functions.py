"""Compares the certified functions with the reference queries of the benchmarks.

For each benchmark runs the equivalent function call, projected to the columns of the reference, and
counts the rows that are only on one side (EXCEPT both ways). Fails if any differs.

Usage:
  python tests/benchmarks/validate_functions.py --target dev [ids...]
"""
from __future__ import annotations

import argparse
import re
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "src" / "scripts"))
from common.benchmarks import read_blocks, sql_of  # noqa: E402
from common.client import Client, add_auth_argument  # noqa: E402
from common.config import PRODUCT_DIR, load_variables, require  # noqa: E402

F = "{schema}."  # replaced by the catalog and schema of the target
DECEMBER = "'2026-12-01', '2026-12-31'"
EQUIVALENTS = {
    "posicion_extremos_bogctg":
        f"SELECT fecha_vuelo, tipo_viaje, moneda, posicion FROM {F}fn_rvn_posicion_competitiva_od('BOG-CTG', '2026-12-01', '2026-12-15', posiciones => 'Superior, Inferior')",
    "posicion_por_fecha_bogctg":
        f"SELECT fecha_vuelo, tipo_viaje, moneda, posicion FROM {F}fn_rvn_posicion_competitiva_od('BOG-CTG', '2026-12-01', '2026-12-15')",
    "proteccion_bogjfk":
        f"SELECT competidor, fecha_vuelo, tipo_viaje, moneda FROM {F}fn_rvn_proteccion_demanda('BOG-JFK')",
    "porcentaje_latam_bogctg":
        f"SELECT tipo_viaje, moneda, pct_inferior FROM {F}fn_rvn_porcentaje_competitivo('2026-12-01', '2026-12-15', mercado_od => 'BOG-CTG', aerolinea_codigo => 'LA')",
    "porcentaje_copa_bogmex":
        f"SELECT tipo_viaje, moneda, pct_inferior FROM {F}fn_rvn_porcentaje_competitivo('2026-12-01', '2026-12-31', mercado_od => 'BOG-MEX', aerolinea_codigo => 'CM')",
    "porcentaje_copa_bogjfk":
        f"SELECT tipo_viaje, moneda, pct_inferior FROM {F}fn_rvn_porcentaje_competitivo('2026-12-01', '2026-12-31', mercado_od => 'BOG-JFK', aerolinea_codigo => 'CM')",
    "porcentaje_copa_boggru":
        f"SELECT tipo_viaje, moneda, pct_inferior FROM {F}fn_rvn_porcentaje_competitivo('2026-12-01', '2026-12-31', mercado_od => 'BOG-GRU', aerolinea_codigo => 'CM')",
    "comparacion_lim_eze_quincena":
        f"SELECT mercado, aerolinea, tipo_viaje, moneda, tarifa_minima FROM {F}fn_rvn_comparacion_mercados('BOG-LIM,BOG-EZE', '2026-12-01', '2026-12-15')",
    "competidor_copa_quincena":
        f"SELECT mercado, tipo_viaje, moneda, pct_inferior FROM {F}fn_rvn_frente_a_competidor('CM', '2026-12-01', '2026-12-15')",
    "comparacion_lim_eze":
        f"SELECT mercado, aerolinea, tipo_viaje, moneda, tarifa_minima FROM {F}fn_rvn_comparacion_mercados('BOG-LIM,BOG-EZE', {DECEMBER})",
    "competidor_copa_diciembre":
        f"SELECT mercado, tipo_viaje, moneda, pct_inferior FROM {F}fn_rvn_frente_a_competidor('CM', {DECEMBER})",
    "tendencia_sam_eur_3_meses":
        f"SELECT aerolinea, tipo_viaje, moneda, direccion FROM {F}fn_rvn_tendencia_regional('Suramérica', 'Europa', '2026-12-01', '3 meses', fecha_datos_desde => 'NULL', aerolinea_codigo => 'NULL')",
    "tendencia_sam_eur_1_mes":
        f"SELECT aerolinea, tipo_viaje, moneda, direccion FROM {F}fn_rvn_tendencia_regional('Suramérica', 'Europa', '2026-12-01', 'mes')",
    "tendencia_sam_eur_semestre":
        f"SELECT aerolinea, tipo_viaje, moneda, direccion FROM {F}fn_rvn_tendencia_regional('Suramérica', 'Europa', '2026-12-01', 'semestre')",
    "tendencia_sam_eur_desde_septiembre":
        f"SELECT aerolinea, tipo_viaje, moneda, direccion FROM {F}fn_rvn_tendencia_regional('Suramérica', 'Europa', '2026-12-01', fecha_datos_desde => '2026-09-01')",
    "domestico_semana":
        f"SELECT fecha_datos, tipo_viaje, moneda, tarifa_av, tarifa_la, tarifa_ja FROM {F}fn_rvn_evolucion_domestica('2026-12-01', 'semana')",
    "domestico_15_dias":
        f"SELECT fecha_datos, tipo_viaje, moneda, tarifa_av, tarifa_la, tarifa_ja FROM {F}fn_rvn_evolucion_domestica('2026-12-01', '15 dias')",
    "domestico_noviembre":
        f"SELECT fecha_datos, tipo_viaje, moneda, tarifa_av, tarifa_la, tarifa_ja FROM {F}fn_rvn_evolucion_domestica('2026-12-01', fecha_datos_desde => '2026-11-01')",
    "domestico_mes":
        f"SELECT fecha_datos, tipo_viaje, moneda, tarifa_av, tarifa_la, tarifa_ja FROM {F}fn_rvn_evolucion_domestica('2026-12-01', 'mes')",
    "variacion_bogmad_mes":
        f"SELECT fecha_vuelo, tipo_viaje, moneda, variacion_pct, direccion FROM {F}fn_rvn_variacion_precio('BOG-MAD', '2026-12-01', '2026-12-07', 'mes', aerolinea_codigo => 'TS')",
    "variacion_bogmad_desde_noviembre":
        f"SELECT fecha_vuelo, tipo_viaje, moneda, variacion_pct, direccion FROM {F}fn_rvn_variacion_precio('BOG-MAD', '2026-12-01', '2026-12-07', fecha_datos_desde => '2026-11-01', aerolinea_codigo => 'TS')",
    "variacion_bogmad_15_dias":
        f"SELECT fecha_vuelo, tipo_viaje, moneda, variacion_pct, direccion FROM {F}fn_rvn_variacion_precio('BOG-MAD', '2026-12-01', '2026-12-07', '15 dias', aerolinea_codigo => 'TS')",
    "variacion_bogmad_semana":
        f"SELECT fecha_vuelo, tipo_viaje, moneda, variacion_pct, direccion FROM {F}fn_rvn_variacion_precio('BOG-MAD', '2026-12-01', '2026-12-07', 'semana', aerolinea_codigo => 'TS')",
}


def references(variables: dict[str, str]) -> dict[str, str]:
    path = PRODUCT_DIR / "tests" / "benchmarks" / "genie_benchmarks.sql"
    return {b["id"]: re.sub(r"\s*ORDER BY[^\n]*$", "", sql_of(b))
            for b in read_blocks(path, variables) if b["kind"] == "benchmark"}


def compare(client: Client, warehouse: str, ref: str, fn: str) -> list[int]:
    sql = f"""SELECT (SELECT COUNT(*) FROM ({ref})) AS rows_ref,
       (SELECT COUNT(*) FROM ({fn})) AS rows_fn,
       (SELECT COUNT(*) FROM (({ref}) EXCEPT ({fn}))) AS only_ref,
       (SELECT COUNT(*) FROM (({fn}) EXCEPT ({ref}))) AS only_fn"""
    return [int(x) for x in client.execute(warehouse, sql)["rows"][0]]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ids", nargs="*")
    ap.add_argument("--target", required=True)
    add_auth_argument(ap)
    a = ap.parse_args()
    variables = load_variables(a.target)
    catalog, schema, warehouse = require(variables, "wf_catalog_semantic", "wf_schema_semantic", "wf_warehouse_id")
    refs, client = references(variables), Client(a.profile)
    calls = {k: q.replace("{schema}", f"{catalog}.{schema}") for k, q in EQUIVALENTS.items()}
    ids = a.ids or sorted(calls)

    def one(k: str):
        error = None
        for _ in range(3):
            try:
                return k, compare(client, warehouse, refs[k], calls[k])
            except Exception as e:  # noqa: BLE001 - network cuts are retried
                error = e
        return k, error

    failures = 0
    with ThreadPoolExecutor(max_workers=4) as pool:
        for k, r in pool.map(one, ids):
            if isinstance(r, Exception):
                failures += 1
                print(f"  ERROR  {k}: {str(r)[:300]}")
                continue
            ok = r[0] == r[1] and r[2] == 0 and r[3] == 0
            failures += not ok
            print(f"  {'OK    ' if ok else 'DIFFERS'} {k}: ref={r[0]} fn={r[1]} only_ref={r[2]} only_fn={r[3]}")
    without = sorted(set(refs) - set(calls))
    if without:
        print("Benchmarks without an equivalent function: " + ", ".join(without))
    print(f"{len(ids) - failures}/{len(ids)} match")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
