-- fn_rvn_frente_a_competidor
-- Share of flight dates in which Tailspin is cheaper than, or competitive with, a
-- competitor, by market, in the markets where both compete.
--
-- The total counts every flight date with an TS fare in the period: dates without
-- a competitor fare stay in the total and count as not competitive. The
-- difference is rounded to 1 decimal before it is compared with the threshold,
-- which is the route threshold unless the user gives another one.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_frente_a_competidor(
  aerolinea_codigo  STRING COMMENT 'IATA code of the competitor, e.g. CM (Copa), LA (LATAM), JA (JetSMART)',
  fecha_vuelo_desde STRING COMMENT 'Date YYYY-MM-DD. First flight date of the queried period',
  fecha_vuelo_hasta STRING COMMENT 'Date YYYY-MM-DD. Last flight date of the queried period',
  umbral_pct        DOUBLE DEFAULT NULL COMMENT 'Competitiveness threshold given by the user, in percentage points (2 = 2 %). NULL = the threshold of each route in the thresholds table',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  mercado                      STRING,
  tipo_viaje                   STRING,
  moneda                       STRING,
  fecha_datos                  DATE,
  fechas_con_tarifa_tailspin    BIGINT,
  fechas_sin_tarifa_competidor BIGINT,
  fechas_inferior              BIGINT,
  fechas_igualdad              BIGINT,
  fechas_superior              BIGINT,
  pct_inferior                 DOUBLE,
  pct_competitivo              DOUBLE,
  umbral_aplicado_pct          DOUBLE,
  origen_umbral                STRING
)
COMMENT 'For each market where the competitor has a fare, trip type and currency: flight dates with an TS fare (the total), how many have no competitor fare, dates on which the TS fare is Inferior (cheaper beyond the threshold), Igualdad (within the threshold) and Superior. pct_inferior = percentage of dates on which TS is cheaper. pct_competitivo = percentage of dates on which TS is competitive (Inferior or Igualdad). Dates without a competitor fare count in the total as not competitive. The difference is rounded to 1 decimal before it is compared with the threshold. Uses the latest data date of each market. Use it for: in the markets where I compete with an airline, what percentage of the time I am cheaper or competitive.'
RETURN
  WITH snap AS (
    SELECT mercado, MEASURE(ultimo_snapshot) AS fecha
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_frente_a_competidor.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.tipo_viaje), 'RT')))
      AND  aerolinea = upper(trim(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.aerolinea_codigo)))
      AND  fecha_observacion >= date_sub(current_date(), 14)
    GROUP BY mercado
  ),
  tailspin AS (
    SELECT a.mercado, a.fecha_vuelo, a.fecha_observacion, a.tipo_viaje, a.moneda, a.umbral_ruta_pct
    FROM (
      SELECT mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda,
             MEASURE(tarifa_minima)             AS tarifa,
             MEASURE(umbral_competitividad_pct) AS umbral_ruta_pct
      FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
      WHERE  (lower(trim(coalesce(fn_rvn_frente_a_competidor.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.tipo_viaje), 'RT')))
        AND  aerolinea = 'TS'
        AND  fecha_observacion >= date_sub(current_date(), 14)
        AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.fecha_vuelo_desde))
                             AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.fecha_vuelo_hasta))
      GROUP BY mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda
    ) a
    JOIN snap s ON s.mercado = a.mercado AND s.fecha = a.fecha_observacion
    WHERE a.tarifa IS NOT NULL
  ),
  competidor AS (
    SELECT c.mercado, c.fecha_vuelo, c.tipo_viaje, c.moneda, c.diferencia_pct
    FROM (
      SELECT mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda,
             MEASURE(diferencia_competencia_pct) AS diferencia_pct
      FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
      WHERE  (lower(trim(coalesce(fn_rvn_frente_a_competidor.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.tipo_viaje), 'RT')))
        AND  aerolinea = upper(trim(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.aerolinea_codigo)))
        AND  fecha_observacion >= date_sub(current_date(), 14)
        AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.fecha_vuelo_desde))
                             AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_frente_a_competidor.fecha_vuelo_hasta))
      GROUP BY mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda
    ) c
    JOIN snap s ON s.mercado = c.mercado AND s.fecha = c.fecha_observacion
  ),
  -- Markets, trip types and currencies in which the competitor quotes in the period.
  presencia AS (
    SELECT DISTINCT mercado, tipo_viaje, moneda FROM competidor
  ),
  fechas AS (
    SELECT a.mercado, a.tipo_viaje, a.moneda, a.fecha_observacion,
           ROUND(CAST(c.diferencia_pct AS DOUBLE), 1)                                      AS diferencia_1d,
           CAST(COALESCE(fn_rvn_frente_a_competidor.umbral_pct, a.umbral_ruta_pct) AS DOUBLE) AS umbral
    FROM   tailspin a
    JOIN   presencia p ON p.mercado = a.mercado AND p.tipo_viaje = a.tipo_viaje AND p.moneda = a.moneda
    LEFT JOIN competidor c ON c.mercado = a.mercado AND c.fecha_vuelo = a.fecha_vuelo
                          AND c.tipo_viaje = a.tipo_viaje AND c.moneda = a.moneda
  ),
  clasificadas AS (
    SELECT f.*,
           CASE WHEN f.diferencia_1d IS NULL OR f.umbral IS NULL THEN NULL
                WHEN f.diferencia_1d >  f.umbral THEN 'Superior'
                WHEN f.diferencia_1d < -f.umbral THEN 'Inferior'
                ELSE 'Igualdad' END AS posicion
    FROM   fechas f
  )
  SELECT mercado, tipo_viaje, moneda,
         CAST(MAX(fecha_observacion) AS DATE),
         COUNT(*),
         COUNT_IF(diferencia_1d IS NULL),
         COUNT_IF(posicion = 'Inferior'),
         COUNT_IF(posicion = 'Igualdad'),
         COUNT_IF(posicion = 'Superior'),
         ROUND(100.0 * COUNT_IF(posicion = 'Inferior') / COUNT(*), 1),
         ROUND(100.0 * COUNT_IF(posicion IN ('Inferior', 'Igualdad')) / COUNT(*), 1),
         MAX(umbral),
         CASE WHEN fn_rvn_frente_a_competidor.umbral_pct IS NULL THEN 'Tabla de umbrales' ELSE 'Indicado por el usuario' END
  FROM   clasificadas
  GROUP BY mercado, tipo_viaje, moneda;
