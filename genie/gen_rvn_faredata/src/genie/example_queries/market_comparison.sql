-- question: Compare the minimum fares of BOG-GRU against BOG-GIG by airline
-- question: How do the prices of each airline compare between one market and another?
-- guidance: Certified function fn_rvn_comparacion_mercados('MARKET1,MARKET2', from, to). By market and airline: minimum fare of the flight period, the flight date on which it occurs and the dates with a fare, with the latest data of each market. Show origin and destination. Ask for the flight period if the question does not give it.
-- parameter: fecha_vuelo_inicio | DATE | First flight date of the queried period
-- parameter: fecha_vuelo_fin | DATE | Last flight date of the queried period
SELECT mercado, origen, destino, aerolinea, tipo_viaje, moneda, fecha_datos,
       tarifa_minima, fecha_vuelo_minima, fechas_con_tarifa
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_comparacion_mercados('BOG-GRU,BOG-GIG', :fecha_vuelo_inicio, :fecha_vuelo_fin)
WHERE  tipo_viaje = 'RT'
ORDER BY mercado, tipo_viaje, tarifa_minima;
