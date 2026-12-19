-- question: On how many flight dates are we expensive, tied or cheap in BOG-CTG?
-- guidance: Summary. Counts the dates by position over the function fn_rvn_posicion_competitiva_od and lists the dates of each position. Use it when the question asks how many dates, or in what proportion, Tailspin is in each position. Ask for the flight period if the question does not give it.
-- parameter: fecha_vuelo_inicio | DATE | First flight date of the queried period
-- parameter: fecha_vuelo_fin | DATE | Last flight date of the queried period
SELECT fecha_datos, tipo_viaje, moneda, posicion,
       COUNT(*) AS fechas,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY tipo_viaje, moneda), 1) AS pct_fechas,
       ARRAY_JOIN(SORT_ARRAY(COLLECT_LIST(CAST(fecha_vuelo AS STRING))), ', ') AS fechas_vuelo
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_posicion_competitiva_od('BOG-CTG', :fecha_vuelo_inicio, :fecha_vuelo_fin)
WHERE  tipo_viaje = 'RT'
GROUP BY fecha_datos, tipo_viaje, moneda, posicion
ORDER BY tipo_viaje, moneda,
         CASE posicion WHEN 'Superior' THEN 1 WHEN 'Igualdad' THEN 2 WHEN 'Inferior' THEN 3 ELSE 4 END;
