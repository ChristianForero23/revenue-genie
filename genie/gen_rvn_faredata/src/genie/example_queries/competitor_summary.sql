-- question: How many dates is each competitor protecting in BOG-JFK?
-- guidance: Summary. One row per competitor over fn_rvn_proteccion_demanda: protected dates, first and last, and average and maximum price premium over TS. Use it when the question asks how many dates or which competitors are protecting; for the detail by date use the function without grouping.
SELECT competidor, nombre_aerolinea, fecha_datos, tipo_viaje, moneda,
       COUNT(*)                      AS fechas_protegidas,
       MIN(fecha_vuelo)              AS primera_fecha,
       MAX(fecha_vuelo)              AS ultima_fecha,
       ROUND(AVG(diferencia_pct), 1) AS sobreprecio_promedio_pct,
       MAX(diferencia_pct)           AS sobreprecio_maximo_pct,
       MAX(umbral_proteccion_pct)    AS umbral_proteccion_pct
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_proteccion_demanda('BOG-JFK')
WHERE  tipo_viaje = 'RT'
GROUP BY competidor, nombre_aerolinea, fecha_datos, tipo_viaje, moneda
ORDER BY fechas_protegidas DESC;
