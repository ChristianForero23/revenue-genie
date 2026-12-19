-- question: To what extent is our price difference against the competition in the NSAM markets due to taxes and to what extent to the base fare, for December flights?
-- question: How much of our price difference against a competitor is explained by taxes?
-- guidance: Certified function fn_rvn_composicion_diferencia(from, to, markets, gerencia, airline). For a management unit pass gerencia and omit markets; for a competitor, aerolinea_codigo. Answer with the row mercado = 'Todos' of each trip type and currency (diferencia_total, diferencia_tax, diferencia_tarifa_base, peso_tax_pct, peso_tarifa_base_pct) and refer to the detail by market. Ask for the flight period if it is not given.
SELECT mercado, tipo_viaje, moneda, fecha_datos_hasta AS fecha_datos, fechas_comparadas,
       tarifa_tailspin, tarifa_competencia, tax_tailspin, tax_competencia,
       diferencia_total, diferencia_tax, diferencia_tarifa_base, peso_tax_pct, peso_tarifa_base_pct
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_composicion_diferencia('2026-12-01', '2026-12-31', gerencia => 'NSAM')
WHERE  tipo_viaje = 'RT'
ORDER BY moneda, tipo_viaje, mercado = 'Todos' DESC, mercado;
