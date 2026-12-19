-- Gold validation · grain, domains and rules (read only). Fixed snapshot: 2026-11-05.

-- @query q03_unicidad_grano
SELECT COUNT(*)                 AS registros,
       COUNT(DISTINCT HashKey)  AS hashkeys_distintos,
       COUNT(DISTINCT RvnFaredatapriceKey) AS llaves_distintas,
       COUNT(*) - COUNT(DISTINCT HashKey) AS duplicados_hashkey
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
WHERE ObsDate = DATE'2026-11-05';

-- @query q04_duplicados_exactos
-- xxhash64 includes NULLs; COUNT(DISTINCT *) drops them and gives a false positive.
SELECT COUNT(*) AS registros,
       COUNT(DISTINCT xxhash64(ObsDate, ObsTime, Source, Carrier, Org, Dst, Pos, DepDate, DepTime,
                               Flight, Stay, Price, PriceOut, FareFamily, FareBasis, FareClass,
                               Currency, ET)) AS filas_distintas_negocio
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
WHERE ObsDate = DATE'2026-11-05';

-- @query q04b_hashkey_repetido_detalle
-- HashKey does not include Source or Stay: shows how the rows that share it differ.
SELECT COUNT(*) AS filas, COUNT(DISTINCT HashKey) AS hashkeys,
       COUNT_IF(sources > 1) AS difieren_source, COUNT_IF(stays > 1) AS difieren_stay,
       COUNT_IF(precios > 1) AS difieren_price
FROM (
  SELECT HashKey, COUNT(*) AS n, COUNT(DISTINCT Source) AS sources,
         COUNT(DISTINCT COALESCE(Stay, '')) AS stays, COUNT(DISTINCT Price) AS precios
  FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE ObsDate = DATE'2026-11-05'
  GROUP BY HashKey HAVING COUNT(*) > 1
);

-- @query q05_rutas_monedas_pos
SELECT CONCAT(Org, Dst)                    AS ruta,
       COUNT(*)                            AS registros,
       COUNT(DISTINCT Carrier)             AS aerolineas,
       ARRAY_JOIN(ARRAY_SORT(COLLECT_SET(Carrier)), ',')  AS codigos,
       ARRAY_JOIN(ARRAY_SORT(COLLECT_SET(Currency)), ',') AS monedas,
       ARRAY_JOIN(ARRAY_SORT(COLLECT_SET(Pos)), ',')      AS pos
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
WHERE ObsDate = DATE'2026-11-05'
GROUP BY ALL
ORDER BY ruta;

-- @query q06_tipo_viaje_concordancia
SELECT CASE WHEN Price = PriceOut THEN 'OW' ELSE 'RT' END              AS por_priceout,
       CASE WHEN Stay IS NULL OR TRIM(Stay) = '' THEN 'OW' ELSE 'RT' END AS por_stay,
       IsPriceOutCalc,
       COUNT(*)                         AS registros,
       COUNT_IF(PriceOut IS NULL)       AS priceout_nulo,
       ROUND(AVG(PriceOut / NULLIF(Price, 0)), 3) AS ratio_priceout_price
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
WHERE ObsDate = DATE'2026-11-05'
GROUP BY ALL
ORDER BY registros DESC;

-- @query q07_completitud_y_dominio
SELECT COUNT(*)                                  AS registros,
       COUNT_IF(Carrier IS NULL OR Org IS NULL OR Dst IS NULL OR DepDate IS NULL
                OR Price IS NULL OR Currency IS NULL OR Pos IS NULL) AS nulos_clave,
       COUNT_IF(Price = 0)                       AS price_cero,
       COUNT_IF(Price < 0)                       AS price_negativo,
       COUNT_IF(PriceUSD IS NULL)                AS priceusd_nulo,
       COUNT_IF(PriceCOP IS NULL)                AS pricecop_nulo,
       COUNT_IF(DepDate < ObsDate)               AS vuelo_antes_de_obs,
       COUNT_IF(LENGTH(Carrier) <> 2)            AS carrier_no_2,
       COUNT_IF(LENGTH(Org) <> 3 OR LENGTH(Dst) <> 3) AS aeropuerto_no_3,
       COUNT_IF(AdvancedPurchase <> DATEDIFF(DepDate, ObsDate)) AS ap_distinto,
       MIN(DATEDIFF(DepDate, ObsDate))           AS ap_min,
       MAX(DATEDIFF(DepDate, ObsDate))           AS ap_max,
       COUNT_IF(Price < 10 AND Currency = 'USD') AS usd_menor_10
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
WHERE ObsDate = DATE'2026-11-05';

-- @query q08_aerolineas_y_source
SELECT Carrier,
       COUNT(DISTINCT Source)                          AS sources,
       ARRAY_JOIN(ARRAY_SORT(COLLECT_SET(Source)), ' | ') AS nombres,
       COUNT(*)                                        AS registros,
       COUNT(DISTINCT CONCAT(Org, Dst))                AS rutas
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
WHERE ObsDate = DATE'2026-11-05'
GROUP BY Carrier
ORDER BY registros DESC;

-- @query q09_registros_por_punto_pharos
WITH puntos AS (
  SELECT Carrier, Org, Dst, Pos, DepDate, Currency,
         CASE WHEN Price = PriceOut THEN 'OW' ELSE 'RT' END AS tipo_viaje,
         COUNT(*) AS registros
  FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE ObsDate = DATE'2026-11-05'
  GROUP BY ALL
)
SELECT COUNT(*) AS puntos_pharos, SUM(registros) AS registros,
       ROUND(AVG(registros), 1) AS promedio_por_punto,
       MAX(registros) AS maximo_por_punto,
       PERCENTILE(registros, 0.5) AS mediana_por_punto
FROM puntos;
