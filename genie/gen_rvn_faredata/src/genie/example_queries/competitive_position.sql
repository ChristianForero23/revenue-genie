-- question: On which dates are we very cheap or uncompetitive for BOG-CTG?
-- question: Where are we expensive or cheap in a market?
-- guidance: Certified function fn_rvn_posicion_competitiva_od(market, from, to, positions) with YYYY-MM-DD dates. When the question only asks where we are expensive or cheap, very expensive or very cheap, or uncompetitive, pass posiciones => 'Superior,Inferior': it returns only those dates. Superior = TS more expensive than the competition beyond the threshold; Inferior = TS cheaper. For the position on every date, omit posiciones. If the user gives a threshold, pass it in umbral_pct in percentage points. Filter tipo_viaje = 'RT' unless the question asks for OW. Ask for the flight period if the question does not give it.
-- parameter: fecha_vuelo_inicio | DATE | First flight date of the queried period
-- parameter: fecha_vuelo_fin | DATE | Last flight date of the queried period
SELECT fecha_vuelo, fecha_datos, tipo_viaje, moneda, tarifa_tailspin, tarifa_competencia,
       diferencia_pct, umbral_competitividad_pct, origen_umbral, posicion, fechas_en_esta_posicion
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_posicion_competitiva_od('BOG-CTG', :fecha_vuelo_inicio, :fecha_vuelo_fin,
                                                         posiciones => 'Superior,Inferior')
WHERE  tipo_viaje = 'RT'
ORDER BY fecha_vuelo, tipo_viaje;
