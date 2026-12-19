-- question: What is the average minimum fare across all routes for December flights?
-- question: What is the average fare of one or more routes over a flight period?
-- guidance: Certified function fn_rvn_tarifa_promedio(from, to, markets, airline). One row per market, trip type and currency, with the latest data. promedio_del_grupo is the average of the markets with that currency and trip type. Present each currency separately, without a single combined figure and without comparing COP with USD.
SELECT mercado, tipo_viaje, moneda, fecha_datos, tarifa_minima, tarifa_promedio, fechas_con_tarifa,
       mercados_del_grupo, promedio_del_grupo
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_tarifa_promedio('2026-12-01', '2026-12-31')
WHERE  tipo_viaje = 'RT'
ORDER BY moneda, tipo_viaje, mercado;
