-- question: What is the competitive position of Tailspin against the competition in a market by flight date?
-- guidance: Certified function fn_rvn_posicion_competitiva_od(market, from, to) with YYYY-MM-DD dates. Returns the position of TS on each flight date with the latest data of the market: Superior, Igualdad or Inferior according to the competitiveness threshold of the route (3 % international, 1 % domestic) or the one given by the user (umbral_pct). Filter tipo_viaje = 'RT' unless the question asks for OW. Ask for the flight period if the question does not give it.
-- parameter: fecha_vuelo_inicio | DATE | First flight date of the queried period
-- parameter: fecha_vuelo_fin | DATE | Last flight date of the queried period
SELECT fecha_vuelo, fecha_datos, tipo_viaje, moneda, tarifa_tailspin, tarifa_competencia,
       diferencia_pct, umbral_competitividad_pct, origen_umbral, posicion, fechas_en_esta_posicion
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_posicion_competitiva_od('BOG-MAD', :fecha_vuelo_inicio, :fecha_vuelo_fin)
WHERE  tipo_viaje = 'RT'
ORDER BY fecha_vuelo, tipo_viaje;
