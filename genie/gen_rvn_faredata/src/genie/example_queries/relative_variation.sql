-- question: How much did the Tailspin fare change in BOG-JFK for flights in the first week of December over the last 15 days?
-- question: Did we raise or lower the price of a route in the last month, for some flight dates?
-- guidance: Variation with a relative period. fn_rvn_variacion_precio with periodo semana, 15 dias, mes or 3 meses, counted back from the latest data date of the market. "Since <month> <day>" or "so far in <month>" = fecha_datos_desde. "My fare", "we raised", "we lowered" or "our price" = airline 'TS'. Say whether the fare went up or down with the direccion column.
SELECT fecha_vuelo, tipo_viaje, moneda, primer_dia_datos, ultimo_dia_datos,
       tarifa_inicial, tarifa_final, variacion_pct, direccion
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_variacion_precio('BOG-JFK', '2026-12-01', '2026-12-07', '15 dias', aerolinea_codigo => 'TS')
WHERE  tipo_viaje = 'RT'
ORDER BY tipo_viaje, fecha_vuelo;
