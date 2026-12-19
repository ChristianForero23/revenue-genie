-- question: Trend of the competitors' minimum fare from South America to North America over the last 3 months, for flights in December 2026
-- question: Did the competition's fares go up or down in the markets of a region?
-- question: How has the minimum fare of each airline from South America to Europe evolved since September, for flights in December?
-- guidance: Certified function fn_rvn_tendencia_regional(region_desde, region_hacia, mes_de_vuelo, periodo, fecha_datos_desde, airline). periodo: semana, 15 dias, mes, 3 meses, semestre or año, counted back from the latest data date of the region. "Since <month>" = fecha_datos_desde with day 1 of that month. For a single competitor, pass its code in airline. Say whether the fare went up or down with the direccion column. For the day-by-day series use the regional series query.
SELECT aerolinea, tipo_viaje, moneda, dias_con_datos, primer_dia_datos, ultimo_dia_datos,
       tarifa_inicial, tarifa_final, tarifa_minima_periodo, tarifa_maxima_periodo,
       variacion_pct, direccion
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_tendencia_regional('Sudamérica', 'Norteamérica', '2026-12-01', '3 meses')
WHERE  tipo_viaje = 'RT'
ORDER BY tipo_viaje, moneda, aerolinea;
