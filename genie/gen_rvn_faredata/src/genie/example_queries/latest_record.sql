-- question: What is the latest record you have, with date and time, for each airline in the RT markets of the EUR management unit for the next 30 days of flights?
-- question: When were the fares of each airline in a market last updated?
-- guidance: Metric view with the measure ultimo_registro (observation date and time). One row per airline, market and trip type. For a management unit filter by gerencia; for a region, by region_origen and region_destino. "RT markets" = tipo_viaje 'RT'. The next N days are measured on the flight date from today. Show the time as it comes.
WITH hoy AS (
  SELECT CAST(from_utc_timestamp(current_timestamp(), 'America/Metropolis') AS DATE) AS fecha
)
SELECT mercado, aerolinea, nombre_aerolinea, tipo_viaje,
       MEASURE(ultimo_registro) AS ultimo_registro
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
WHERE  gerencia = 'EUR'
  AND  tipo_viaje = 'RT'
  AND  fecha_vuelo BETWEEN (SELECT fecha FROM hoy) AND date_add((SELECT fecha FROM hoy), 30)
  AND  fecha_observacion >= date_sub(current_date(), 14)
GROUP BY mercado, aerolinea, nombre_aerolinea, tipo_viaje
ORDER BY mercado, aerolinea;
