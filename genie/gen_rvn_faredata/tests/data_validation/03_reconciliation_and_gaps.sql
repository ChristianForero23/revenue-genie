-- Gold validation · reconciliation with Pharos, missing days and duplicates (read only)

-- @query q10_pharos_bogmad_av
-- BOG-MAD, TS, flight 2026-06-11, snapshot 2026-06-01: compare tarifa_min with Pharos.
SELECT Carrier, Org, Dst, Pos, DepDate, ObsDate, Currency,
       CASE WHEN Price = PriceOut THEN 'OW' ELSE 'RT' END AS tipo_viaje,
       COUNT(*)      AS registros,
       MIN(Price)    AS tarifa_min,
       MIN(PriceUSD) AS tarifa_min_usd,
       MAX(Price)    AS tarifa_max
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
WHERE ObsDate = DATE'2026-06-01' AND DepDate = DATE'2026-06-11'
  AND Org = 'BOG' AND Dst = 'MAD'
GROUP BY ALL
ORDER BY Carrier, tipo_viaje;

-- @query q11_snapshots_faltantes_por_mes
WITH dias AS (
  SELECT explode(sequence(DATE'2023-01-01', DATE'2026-11-05')) AS dia
), obs AS (
  SELECT DISTINCT ObsDate FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
)
SELECT DATE_TRUNC('MONTH', d.dia) AS mes,
       COUNT(*) AS dias_sin_snapshot,
       ARRAY_JOIN(COLLECT_LIST(CAST(DAY(d.dia) AS STRING)), ',') AS dias
FROM dias d LEFT ANTI JOIN obs o ON o.ObsDate = d.dia
GROUP BY ALL
ORDER BY mes;

-- @query q12_rutas_por_dia_semana_90d
SELECT DAYOFWEEK(ObsDate) AS dia_semana_1dom,
       COUNT(DISTINCT ObsDate) AS snapshots,
       ROUND(AVG(rutas), 1) AS rutas_promedio,
       ARRAY_JOIN(ARRAY_SORT(ARRAY_DISTINCT(FLATTEN(COLLECT_LIST(lista)))), ',') AS rutas_capturadas
FROM (
  SELECT ObsDate, COUNT(DISTINCT CONCAT(Org, Dst)) AS rutas,
         COLLECT_SET(CONCAT(Org, Dst)) AS lista
  FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE ObsDate >= date_sub(DATE'2026-11-05', 90)
  GROUP BY ObsDate
)
GROUP BY ALL
ORDER BY dia_semana_1dom;

-- @query q13_detalle_duplicados_negocio
WITH g AS (
  SELECT ObsDate, ObsTime, Source, Carrier, Org, Dst, Pos, DepDate, DepTime, Flight,
         Stay, Price, PriceOut, FareFamily, FareBasis, FareClass, Currency, ET,
         COUNT(*) AS n,
         COUNT(DISTINCT HashKey) AS hashes,
         COUNT(DISTINCT IsPriceOutCalc) AS ispoc,
         COUNT(DISTINCT Tax) AS taxes,
         COUNT(DISTINCT SeatsAvl) AS seats
  FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE ObsDate = DATE'2026-11-05'
  GROUP BY ALL
  HAVING COUNT(*) > 1
)
SELECT COUNT(*) AS grupos_duplicados, SUM(n) AS filas_en_grupos,
       COUNT_IF(hashes > 1) AS con_hash_distinto,
       COUNT_IF(seats > 1) AS difieren_en_seatsavl,
       COUNT_IF(taxes > 1) AS difieren_en_tax,
       COUNT_IF(ispoc > 1) AS difieren_en_ispriceoutcalc
FROM g;
