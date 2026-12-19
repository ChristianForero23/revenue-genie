-- question: For BOG-JFK, which periods are my competitors protecting that I am not?
-- question: Who is charging much more than us in a market, and on which dates?
-- guidance: Certified function fn_rvn_proteccion_demanda(market, from, to, airline). Returns the flight dates on which each competitor protects demand (charges more than TS above the protection threshold) in short anticipation, with the latest data. Without flight dates it uses from today: do not ask for the period. If umbral_proteccion_pct is NULL, report that the threshold is not defined. If the user gives a threshold, pass it in umbral_pct in percentage points. Filter tipo_viaje = 'RT' unless the question asks for OW.
SELECT competidor, nombre_aerolinea, fecha_vuelo, fecha_datos, tipo_viaje, moneda,
       tarifa_tailspin, tarifa_competidor, diferencia_pct, umbral_proteccion_pct, origen_umbral
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_proteccion_demanda('BOG-JFK')
WHERE  tipo_viaje = 'RT'
ORDER BY fecha_vuelo, competidor;
