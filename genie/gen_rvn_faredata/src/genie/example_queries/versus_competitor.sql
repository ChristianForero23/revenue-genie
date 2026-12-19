-- question: In the markets where I compete with Copa, what percentage of the time is my minimum fare lower over the next 3 months?
-- question: Against one airline, on what percentage of flight dates are we cheaper, market by market?
-- guidance: Certified function fn_rvn_frente_a_competidor(airline, from, to, umbral_pct). One row per market where the competitor has a fare, trip type and currency, with the dates with an TS fare (the total), the dates without a competitor fare (they count as not competitive), the dates on which the TS fare is Inferior (cheaper), Igualdad (tied) and Superior, pct_inferior (cheaper) and pct_competitivo (Inferior or Igualdad), with the latest data of each market. If the user gives a threshold, pass it in umbral_pct in percentage points. Filter tipo_viaje = 'RT' unless the question asks for OW. "Next N months" = flight dates from today to add_months(today, N).
SELECT mercado, tipo_viaje, moneda, fecha_datos, fechas_con_tarifa_tailspin, fechas_sin_tarifa_competidor,
       fechas_inferior, fechas_igualdad, fechas_superior, pct_inferior, pct_competitivo, umbral_aplicado_pct, origen_umbral
FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_frente_a_competidor('CM', CAST(current_date() AS STRING), CAST(add_months(current_date(), 3) AS STRING))
WHERE  tipo_viaje = 'RT'
ORDER BY mercado, tipo_viaje, moneda;
