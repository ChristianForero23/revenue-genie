-- question: How much did the minimum fare of Tailspin and the competition change in BOG-MAD for each flight date from December 1 to 7, 2026, between the data of November 1 and November 6, 2026?
-- guidance: Certified function fn_rvn_variacion_precio(market, flight_from, flight_to, periodo, fecha_datos_desde, fecha_datos_hasta, airline). By flight date and airline: fare on the first and last data day of the period, % variation and direction. With explicit data dates, pass fecha_datos_desde and fecha_datos_hasta. airline NULL = all. Ask for the flight dates if the question does not give them.
SELECT fecha_vuelo, aerolinea, tipo_viaje, moneda, primer_dia_datos, ultimo_dia_datos,
       tarifa_inicial, tarifa_final, variacion_pct, direccion
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_variacion_precio('BOG-MAD', '2026-12-01', '2026-12-07',
                                  fecha_datos_desde => '2026-11-01', fecha_datos_hasta => '2026-11-06')
WHERE  tipo_viaje = 'RT'
ORDER BY fecha_vuelo, tipo_viaje, aerolinea;
