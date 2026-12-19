-- question: What percentage of the time am I cheaper than a competitor across all markets?
-- question: In what percentage of comparisons is Tailspin cheaper than each competitor across all markets?
-- question: On what percentage of days am I competitive against JetSMART in the domestic markets?
-- guidance: Certified function fn_rvn_porcentaje_competitivo(from, to, market, airline, umbral_pct, gerencia). For a management unit, pass gerencia (DOMESTIC, CAM, ...) and omit market. One row per competitor, trip type and currency with the dates with an TS fare (the total), the dates without a competitor fare (they count as not competitive), the times the TS fare is Inferior (cheaper), Igualdad (tied) and Superior, pct_inferior (cheaper) and pct_competitivo (Inferior or Igualdad: "being competitive"), with the latest data of each market. If the user gives a threshold, pass it in umbral_pct in percentage points. Filter tipo_viaje = 'RT' unless the question asks for OW. market NULL = all markets, airline NULL = all competitors. If the question does not state the markets (nor "all markets", a region or "domestic"), ask for them. Ask for the flight period if it is not given.
-- parameter: fecha_vuelo_inicio | DATE | First flight date of the queried period
-- parameter: fecha_vuelo_fin | DATE | Last flight date of the queried period
SELECT competidor, tipo_viaje, moneda, fecha_datos_desde, fecha_datos_hasta, mercados,
       fechas_con_tarifa_tailspin, fechas_sin_tarifa_competidor, veces_inferior, veces_igualdad, veces_superior,
       pct_inferior, pct_competitivo, umbral_min_pct, umbral_max_pct, origen_umbral
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_porcentaje_competitivo(:fecha_vuelo_inicio, :fecha_vuelo_fin)
WHERE  tipo_viaje = 'RT'
ORDER BY competidor, tipo_viaje, moneda;
