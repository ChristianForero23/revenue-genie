-- =============================================================================
-- Metric view against direct Gold queries (read only)
--
-- Each test computes the same twice and compares both with EXCEPT. Expected:
-- solo_mv = 0 and solo_gold = 0. Fixed snapshot: 2026-11-05.
-- The Gold side has the thresholds in force written down (1 % domestic, 3 %
-- international, 30 % protection): if routes.csv changes them, update them here.
-- =============================================================================

-- @query t01_tarifa_minima_por_punto
WITH mv AS (
  SELECT aerolinea, mercado, punto_venta, fecha_vuelo, fecha_observacion, tipo_viaje, moneda,
         MEASURE(tarifa_minima) AS tarifa
  FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
  WHERE  fecha_observacion = DATE'2026-11-05' AND mercado IN ('BOG-MAD', 'BOG-CTG', 'BOG-JFK')
  GROUP BY aerolinea, mercado, punto_venta, fecha_vuelo, fecha_observacion, tipo_viaje, moneda
),
g AS (
  SELECT Carrier, CONCAT(Org, '-', Dst), Pos, DepDate, ObsDate,
         CASE WHEN Price = PriceOut THEN 'OW' ELSE 'RT' END, Currency, MIN(Price)
  FROM   ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE  ObsDate = DATE'2026-11-05' AND Price > 0 AND CONCAT(Org, '-', Dst) IN ('BOG-MAD', 'BOG-CTG', 'BOG-JFK')
  GROUP BY ALL
)
SELECT (SELECT COUNT(*) FROM mv) AS filas_mv, (SELECT COUNT(*) FROM g) AS filas_gold,
       (SELECT COUNT(*) FROM (SELECT * FROM mv EXCEPT SELECT * FROM g)) AS solo_mv,
       (SELECT COUNT(*) FROM (SELECT * FROM g EXCEPT SELECT * FROM mv)) AS solo_gold

-- @query t02_posicion_toda_la_competencia
WITH mv AS (
  SELECT mercado, fecha_vuelo, tipo_viaje, moneda,
         MEASURE(tarifa_minima_tailspin) AS av, MEASURE(tarifa_minima_competencia) AS comp,
         ROUND(MEASURE(diferencia_competencia_pct), 6) AS dif, MEASURE(posicion_competitiva) AS posicion
  FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
  WHERE  fecha_observacion = DATE'2026-11-05' AND mercado IN ('BOG-CTG', 'BOG-MAD')
  GROUP BY mercado, fecha_vuelo, tipo_viaje, moneda
),
p AS (
  SELECT Carrier, CONCAT(Org, '-', Dst) AS mercado, DepDate, CASE WHEN Price = PriceOut THEN 'OW' ELSE 'RT' END AS tv,
         Currency, MIN(Price) AS t
  FROM   ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE  ObsDate = DATE'2026-11-05' AND Price > 0 AND CONCAT(Org, '-', Dst) IN ('BOG-CTG', 'BOG-MAD')
  GROUP BY ALL
),
a AS (
  SELECT mercado, DepDate, tv, Currency,
         MIN(t) FILTER (WHERE Carrier = 'TS') AS av, MIN(t) FILTER (WHERE Carrier <> 'TS') AS comp
  FROM p GROUP BY ALL
),
g AS (
  SELECT mercado, DepDate, tv, Currency, av, comp,
         ROUND(100 * (av - comp) / NULLIF(comp, 0), 6) AS dif,
         CASE WHEN av IS NULL OR comp IS NULL THEN NULL
              WHEN 100 * (av - comp) / comp >  CASE WHEN mercado IN ('BOG-MDE', 'BOG-CTG', 'BAQ-BOG', 'BOG-CLO', 'BOG-SMR', 'BOG-CUC', 'GYE-UIO') THEN 1 ELSE 3 END THEN 'Superior'
              WHEN 100 * (av - comp) / comp < -CASE WHEN mercado IN ('BOG-MDE', 'BOG-CTG', 'BAQ-BOG', 'BOG-CLO', 'BOG-SMR', 'BOG-CUC', 'GYE-UIO') THEN 1 ELSE 3 END THEN 'Inferior'
              ELSE 'Igualdad' END AS posicion
  FROM a
)
SELECT (SELECT COUNT(*) FROM mv) AS filas_mv, (SELECT COUNT(*) FROM g) AS filas_gold,
       (SELECT COUNT(*) FROM (SELECT * FROM mv EXCEPT SELECT * FROM g)) AS solo_mv,
       (SELECT COUNT(*) FROM (SELECT * FROM g EXCEPT SELECT * FROM mv)) AS solo_gold,
       (SELECT COUNT_IF(posicion IS NOT NULL) FROM mv) AS posiciones_calculadas

-- @query t03_posicion_por_competidor
WITH mv AS (
  SELECT aerolinea, mercado, fecha_vuelo, tipo_viaje, moneda,
         ROUND(MEASURE(diferencia_competencia_pct), 6) AS dif, MEASURE(posicion_competitiva) AS posicion
  FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
  WHERE  fecha_observacion = DATE'2026-11-05' AND aerolinea <> 'TS'
  GROUP BY aerolinea, mercado, fecha_vuelo, tipo_viaje, moneda
),
p AS (
  SELECT Carrier, CONCAT(Org, '-', Dst) AS mercado, Pos, DepDate, CASE WHEN Price = PriceOut THEN 'OW' ELSE 'RT' END AS tv,
         Currency, MIN(Price) AS t
  FROM   ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE  ObsDate = DATE'2026-11-05' AND Price > 0
  GROUP BY ALL
),
g AS (
  SELECT c.Carrier, c.mercado, c.DepDate, c.tv, c.Currency,
         ROUND(100 * (av.t - c.t) / NULLIF(c.t, 0), 6) AS dif,
         CASE WHEN av.t IS NULL THEN NULL
              WHEN 100 * (av.t - c.t) / c.t >  CASE WHEN c.mercado IN ('BOG-MDE', 'BOG-CTG', 'BAQ-BOG', 'BOG-CLO', 'BOG-SMR', 'BOG-CUC', 'GYE-UIO') THEN 1 ELSE 3 END THEN 'Superior'
              WHEN 100 * (av.t - c.t) / c.t < -CASE WHEN c.mercado IN ('BOG-MDE', 'BOG-CTG', 'BAQ-BOG', 'BOG-CLO', 'BOG-SMR', 'BOG-CUC', 'GYE-UIO') THEN 1 ELSE 3 END THEN 'Inferior'
              ELSE 'Igualdad' END AS posicion
  FROM p c
  LEFT JOIN p av ON av.Carrier = 'TS' AND av.mercado = c.mercado AND av.Pos = c.Pos AND av.DepDate = c.DepDate
                AND av.tv = c.tv AND av.Currency = c.Currency
  WHERE c.Carrier <> 'TS'
)
SELECT (SELECT COUNT(*) FROM mv) AS filas_mv, (SELECT COUNT(*) FROM g) AS filas_gold,
       (SELECT COUNT(*) FROM (SELECT * FROM mv EXCEPT SELECT * FROM g)) AS solo_mv,
       (SELECT COUNT(*) FROM (SELECT * FROM g EXCEPT SELECT * FROM mv)) AS solo_gold,
       (SELECT COUNT_IF(posicion = 'Inferior') FROM mv) AS inferior,
       (SELECT COUNT_IF(posicion = 'Igualdad') FROM mv) AS igualdad,
       (SELECT COUNT_IF(posicion = 'Superior') FROM mv) AS superior

-- @query t04_proteccion_demanda
WITH mv AS (
  SELECT aerolinea, fecha_vuelo, tipo_viaje, moneda,
         ROUND(MEASURE(diferencia_proteccion_pct), 6) AS dif, MEASURE(protege_demanda) AS protege
  FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
  WHERE  fecha_observacion = DATE'2026-11-05' AND mercado = 'BOG-JFK' AND aerolinea <> 'TS'
    AND  segmento_anticipacion = 'Corta'
  GROUP BY aerolinea, fecha_vuelo, tipo_viaje, moneda
),
p AS (
  SELECT Carrier, DepDate, CASE WHEN Price = PriceOut THEN 'OW' ELSE 'RT' END AS tv, Currency, MIN(Price) AS t
  FROM   ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE  ObsDate = DATE'2026-11-05' AND Price > 0 AND Org = 'BOG' AND Dst = 'JFK'
    AND  DATEDIFF(DepDate, ObsDate) <= 30
  GROUP BY ALL
),
g AS (
  SELECT c.Carrier, c.DepDate, c.tv, c.Currency,
         ROUND(100 * (c.t - av.t) / NULLIF(av.t, 0), 6) AS dif,
         CASE WHEN av.t IS NULL THEN NULL ELSE 100 * (c.t - av.t) / av.t > 30 END AS protege
  FROM p c
  LEFT JOIN p av ON av.Carrier = 'TS' AND av.DepDate = c.DepDate AND av.tv = c.tv AND av.Currency = c.Currency
  WHERE c.Carrier <> 'TS'
)
SELECT (SELECT COUNT(*) FROM mv) AS filas_mv, (SELECT COUNT(*) FROM g) AS filas_gold,
       (SELECT COUNT(*) FROM (SELECT * FROM mv EXCEPT SELECT * FROM g)) AS solo_mv,
       (SELECT COUNT(*) FROM (SELECT * FROM g EXCEPT SELECT * FROM mv)) AS solo_gold,
       (SELECT COUNT_IF(protege) FROM mv) AS fechas_protegidas

-- @query t05_ultimo_snapshot_por_mercado
WITH mv AS (
  SELECT mercado, MEASURE(ultimo_snapshot) AS ultimo
  FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
  GROUP BY mercado
),
g AS (
  SELECT CONCAT(Org, '-', Dst), MAX(ObsDate)
  FROM   ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE  Price > 0
  GROUP BY ALL
)
SELECT (SELECT COUNT(*) FROM mv) AS filas_mv, (SELECT COUNT(*) FROM g) AS filas_gold,
       (SELECT COUNT(*) FROM (SELECT * FROM mv EXCEPT SELECT * FROM g)) AS solo_mv,
       (SELECT COUNT(*) FROM (SELECT * FROM g EXCEPT SELECT * FROM mv)) AS solo_gold,
       (SELECT MIN(ultimo) FROM mv) AS ultimo_min, (SELECT MAX(ultimo) FROM mv) AS ultimo_max

-- @query t06_umbrales_por_ruta
SELECT COUNT(*) AS rutas,
       MIN(competitividad) AS competitividad_min, MAX(competitividad) AS competitividad_max,
       MIN(proteccion) AS proteccion_min, MAX(proteccion) AS proteccion_max
FROM (
  SELECT ruta, MEASURE(umbral_competitividad_pct) AS competitividad,
         MEASURE(umbral_proteccion_pct) AS proteccion
  FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
  WHERE  fecha_observacion = DATE'2026-11-05'
  GROUP BY ruta
)

-- @query t07_region_por_mercado
WITH mv AS (
  SELECT origen, destino, region_origen, region_destino, gerencia, MEASURE(registros_fuente) AS registros
  FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
  WHERE  fecha_observacion = DATE'2026-11-05'
  GROUP BY origen, destino, region_origen, region_destino, gerencia
),
t AS (
  SELECT origen, destino, region_origen, region_destino, gerencia
  FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_mercados_region
)
SELECT (SELECT COUNT(*) FROM mv) AS filas_mv, (SELECT COUNT(*) FROM t) AS filas_tabla,
       (SELECT COUNT(*) FROM (SELECT origen, destino, region_origen, region_destino, gerencia FROM mv EXCEPT SELECT * FROM t)) AS solo_mv,
       (SELECT COUNT(*) FROM (SELECT * FROM t EXCEPT SELECT origen, destino, region_origen, region_destino, gerencia FROM mv)) AS solo_tabla,
       (SELECT COUNT(*) FROM mv WHERE region_origen IS NULL OR region_destino IS NULL) AS sin_region,
       (SELECT COUNT(*) FROM mv WHERE gerencia IS NULL) AS sin_gerencia
