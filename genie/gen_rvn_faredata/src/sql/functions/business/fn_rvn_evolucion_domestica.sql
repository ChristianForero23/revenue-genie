-- fn_rvn_evolucion_domestica
-- Daily evolution of the TS minimum fare against LA and JA in the domestic
-- markets where the three have a fare in the period.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_evolucion_domestica(
  mes_de_vuelo      STRING COMMENT 'Any date of the queried flight month, e.g. 2026-12-01 for December 2026',
  periodo           STRING DEFAULT 'semana' COMMENT 'Data days ending on the latest data date: semana (7 days), 15 dias, mes or 3 meses',
  fecha_datos_desde STRING DEFAULT NULL     COMMENT 'Explicit first data day ("so far in November" = 2026-11-01). If given, it replaces periodo',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  fecha_datos          DATE,
  tipo_viaje           STRING,
  moneda               STRING,
  tarifa_av            DOUBLE,
  tarifa_la            DOUBLE,
  tarifa_ja            DOUBLE,
  aerolinea_mas_barata STRING,
  av_frente_a_la       STRING,
  av_frente_a_ja       STRING,
  umbral_competitividad_pct DOUBLE,
  variacion_av_pct     DOUBLE,
  mercados             BIGINT
)
COMMENT 'One row per data date, trip type and currency with the minimum fare of Tailspin (TS), LATAM (LA) and JetSMART (JA) in the domestic markets where all three have a fare, the cheapest airline of the day, the position of TS against each one (Superior if the TS fare exceeds the competitor fare by more than the domestic competitiveness threshold, Igualdad within the threshold, Inferior if it is lower by more than the threshold), the threshold applied and the % variation of TS since the first day of the period. Use it for: how TS evolved day by day against LA and JA in domestic markets.'
RETURN
  WITH ultimo AS (
    SELECT MEASURE(ultimo_snapshot)                     AS hasta,
           CAST(MEASURE(umbral_competitividad_pct) AS DOUBLE) AS umbral
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_evolucion_domestica.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_evolucion_domestica.tipo_viaje), 'RT')))
      AND  tipo_mercado = 'Doméstico'
      AND  fecha_observacion >= date_sub(current_date(), 14)
  ),
  ventana AS (
    SELECT hasta,
           to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_evolucion_domestica.fecha_datos_desde)) IS NOT NULL AS explicito,
           COALESCE(to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_evolucion_domestica.fecha_datos_desde)),
                    ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_inicio_periodo(
                      hasta, COALESCE(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_evolucion_domestica.periodo), 'semana'))) AS desde
    FROM ultimo
  ),
  periodo_datos AS (
    SELECT t.mercado, t.aerolinea, t.fecha_observacion, t.tipo_viaje, t.moneda, t.tarifa
    FROM (
      SELECT mercado, aerolinea, fecha_observacion, tipo_viaje, moneda,
             MEASURE(tarifa_minima) AS tarifa
      FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
      WHERE  (lower(trim(coalesce(fn_rvn_evolucion_domestica.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_evolucion_domestica.tipo_viaje), 'RT')))
        AND  tipo_mercado = 'Doméstico'
        AND  aerolinea IN ('TS', 'LA', 'JA')
        AND  mes_vuelo = CAST(trunc(to_date(fn_rvn_evolucion_domestica.mes_de_vuelo), 'MM') AS DATE)
      GROUP BY mercado, aerolinea, fecha_observacion, tipo_viaje, moneda
    ) t
    JOIN ventana v
      ON t.fecha_observacion <= v.hasta
     AND (t.fecha_observacion > v.desde OR (v.explicito AND t.fecha_observacion = v.desde))
  ),
  mercados AS (
    SELECT mercado FROM periodo_datos GROUP BY mercado HAVING COUNT(DISTINCT aerolinea) = 3
  ),
  diario AS (
    SELECT p.fecha_observacion, p.tipo_viaje, p.moneda,
           CAST(MIN(p.tarifa) FILTER (WHERE p.aerolinea = 'TS') AS DOUBLE) AS tarifa_av,
           CAST(MIN(p.tarifa) FILTER (WHERE p.aerolinea = 'LA') AS DOUBLE) AS tarifa_la,
           CAST(MIN(p.tarifa) FILTER (WHERE p.aerolinea = 'JA') AS DOUBLE) AS tarifa_ja,
           COUNT(DISTINCT p.mercado) AS mercados
    FROM   periodo_datos p
    JOIN   mercados m ON m.mercado = p.mercado
    GROUP BY p.fecha_observacion, p.tipo_viaje, p.moneda
  )
  SELECT CAST(fecha_observacion AS DATE), tipo_viaje, moneda, ROUND(tarifa_av, 1), ROUND(tarifa_la, 1), ROUND(tarifa_ja, 1),
         CASE WHEN tarifa_av <= LEAST(tarifa_la, tarifa_ja) THEN 'TS'
              WHEN tarifa_la <= LEAST(tarifa_av, tarifa_ja) THEN 'LA'
              ELSE 'JA' END,
         CASE WHEN tarifa_av IS NULL OR tarifa_la IS NULL THEN NULL
              WHEN 100 * (tarifa_av - tarifa_la) / tarifa_la >  u.umbral THEN 'Superior'
              WHEN 100 * (tarifa_av - tarifa_la) / tarifa_la < -u.umbral THEN 'Inferior'
              ELSE 'Igualdad' END,
         CASE WHEN tarifa_av IS NULL OR tarifa_ja IS NULL THEN NULL
              WHEN 100 * (tarifa_av - tarifa_ja) / tarifa_ja >  u.umbral THEN 'Superior'
              WHEN 100 * (tarifa_av - tarifa_ja) / tarifa_ja < -u.umbral THEN 'Inferior'
              ELSE 'Igualdad' END,
         u.umbral,
         ROUND(100 * (tarifa_av - FIRST_VALUE(tarifa_av) OVER (PARTITION BY tipo_viaje, moneda ORDER BY fecha_observacion))
               / FIRST_VALUE(tarifa_av) OVER (PARTITION BY tipo_viaje, moneda ORDER BY fecha_observacion), 1),
         mercados
  FROM   diario
  CROSS JOIN ultimo u;
