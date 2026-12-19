-- Gold validation · coverage, freshness and continuity (read only)

-- @query q01_rango_temporal
SELECT MIN(ObsDate)            AS primer_snapshot,
       MAX(ObsDate)            AS ultimo_snapshot,
       COUNT(DISTINCT ObsDate) AS snapshots,
       DATEDIFF(MAX(ObsDate), MIN(ObsDate)) + 1 AS dias_calendario,
       DATEDIFF(current_date(), MAX(ObsDate))  AS dias_desde_ultimo,
       COUNT_IF(ObsDate > current_date())      AS obs_futuras
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares};

-- @query q02_volumen_ultimos_45_dias
SELECT ObsDate,
       COUNT(*)                               AS registros,
       COUNT(DISTINCT ObsTime)                AS capturas_distintas,
       COUNT(DISTINCT CONCAT(Org, Dst))       AS rutas,
       COUNT(DISTINCT Carrier)                AS aerolineas
FROM ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
WHERE ObsDate >= date_sub(current_date(), 45)
GROUP BY ObsDate
ORDER BY ObsDate;
