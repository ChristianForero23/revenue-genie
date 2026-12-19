-- question: How have TS prices evolved for flights in August, over the last week of observation, in domestic markets against LA and JA?
-- question: In domestic markets, how have we done day by day against LATAM and JetSMART so far in November?
-- guidance: Certified function fn_rvn_evolucion_domestica(mes_de_vuelo, periodo, fecha_datos_desde). One row per data date with the minimum fare of TS, LA and JA in the domestic markets where all three have a fare, the cheapest of the day, the position of TS against each one (Superior, Igualdad or Inferior with the domestic threshold of 1 %) and the variation of TS. periodo: semana, 15 dias, mes, 3 meses. "So far in <month>" = fecha_datos_desde with day 1 of that month. A month without a year = the current month or its next occurrence (in November 2026, August = August 2027).
SELECT fecha_datos, tipo_viaje, moneda, tarifa_av, tarifa_la, tarifa_ja, aerolinea_mas_barata,
       av_frente_a_la, av_frente_a_ja, umbral_competitividad_pct, variacion_av_pct
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_evolucion_domestica('2027-08-01', 'semana')
WHERE  tipo_viaje = 'RT'
ORDER BY tipo_viaje, moneda, fecha_datos;
