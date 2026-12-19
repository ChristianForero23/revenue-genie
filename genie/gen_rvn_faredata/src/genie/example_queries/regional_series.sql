-- question: Show the series by data date of the minimum fare of each airline from South America to North America over the last 3 months, for flights in December 2026
-- guidance: Series. One row per airline and data date with the minimum fare and the average of the daily minimums. Use it only if the question asks for the series, the detail by data date or a chart; to describe the trend use the regional trend. For a region, filter by region_origen and region_destino.
WITH hoy AS (
  SELECT CAST(from_utc_timestamp(current_timestamp(), 'America/Metropolis') AS DATE) AS fecha
)
SELECT aerolinea, fecha_observacion AS fecha_datos, tipo_viaje, moneda,
       MEASURE(tarifa_minima)                    AS tarifa_min,
       ROUND(MEASURE(promedio_tarifa_minima), 1) AS promedio_tarifa_min
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
WHERE  region_origen = 'Sudamérica' AND region_destino = 'Norteamérica'
  AND  mes_vuelo = DATE'2026-12-01'
  AND  tipo_viaje = 'RT'
  AND  fecha_observacion >= add_months((SELECT fecha FROM hoy), -3)
GROUP BY aerolinea, fecha_observacion, tipo_viaje, moneda
ORDER BY aerolinea, fecha_datos;
