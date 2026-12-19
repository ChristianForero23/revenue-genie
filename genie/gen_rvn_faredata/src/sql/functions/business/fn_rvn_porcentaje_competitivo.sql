-- fn_rvn_porcentaje_competitivo
-- Share of flight dates in which Tailspin is cheaper than, or competitive with,
-- each competitor, with the latest data date of each market.
--
-- The total counts every flight date with an TS fare in the markets where the
-- competitor quotes that trip type and currency: dates without a competitor fare
-- stay in the total and count as not competitive. The difference is rounded to
-- 1 decimal before it is compared with the threshold, which is the route
-- threshold unless the user gives another one.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_porcentaje_competitivo(
  fecha_vuelo_desde STRING COMMENT 'Date YYYY-MM-DD. First flight date of the queried period',
  fecha_vuelo_hasta STRING COMMENT 'Date YYYY-MM-DD. Last flight date of the queried period',
  mercado_od        STRING DEFAULT NULL COMMENT 'Market to limit the calculation to, e.g. BOG-MAD. NULL = all markets',
  aerolinea_codigo  STRING DEFAULT NULL COMMENT 'IATA code of a competitor (e.g. LA, CM). NULL = all competitors',
  umbral_pct        DOUBLE DEFAULT NULL COMMENT 'Competitiveness threshold given by the user, in percentage points (2 = 2 %). NULL = the threshold of each route in the thresholds table',
  gerencia          STRING DEFAULT NULL COMMENT 'RM management unit to limit the calculation to: CAM, DOMESTIC, EUR, NAM, NSAM or SSAM. NULL = all',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  competidor                  STRING,
  tipo_viaje                  STRING,
  moneda                      STRING,
  fecha_datos_desde           DATE,
  fecha_datos_hasta           DATE,
  mercados                    BIGINT,
  fechas_con_tarifa_tailspin   BIGINT,
  fechas_sin_tarifa_competidor BIGINT,
  veces_inferior              BIGINT,
  veces_igualdad              BIGINT,
  veces_superior              BIGINT,
  pct_inferior                DOUBLE,
  pct_competitivo             DOUBLE,
  umbral_min_pct              DOUBLE,
  umbral_max_pct              DOUBLE,
  origen_umbral               STRING
)
COMMENT 'By competitor, trip type and currency: flight dates with an TS fare (the total), how many of them have no competitor fare, times the TS fare is Inferior (cheaper beyond the threshold), Igualdad (within the threshold) and Superior. pct_inferior = percentage of dates on which TS is cheaper. pct_competitivo = percentage of dates on which TS is competitive (Inferior or Igualdad). Dates without a competitor fare count in the total as not competitive. The difference is rounded to 1 decimal before it is compared with the threshold. Uses the latest data date of each market. Use it for: what percentage of the time I am cheaper or competitive against each competitor, in all markets, in a management unit or in one market.'
RETURN
  WITH snap AS (
    SELECT mercado, MEASURE(ultimo_snapshot) AS fecha
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_porcentaje_competitivo.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.tipo_viaje), 'RT')))
      AND  fecha_observacion >= date_sub(current_date(), 14)
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.mercado_od) IS NULL
            OR mercado = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.mercado_od)))
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.gerencia) IS NULL
            OR gerencia = upper(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.gerencia)))
    GROUP BY mercado
  ),
  tailspin AS (
    SELECT a.mercado, a.fecha_vuelo, a.fecha_observacion, a.tipo_viaje, a.moneda, a.umbral_ruta_pct
    FROM (
      SELECT mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda,
             MEASURE(tarifa_minima)             AS tarifa,
             MEASURE(umbral_competitividad_pct) AS umbral_ruta_pct
      FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
      WHERE  (lower(trim(coalesce(fn_rvn_porcentaje_competitivo.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.tipo_viaje), 'RT')))
        AND  aerolinea = 'TS'
        AND  fecha_observacion >= date_sub(current_date(), 14)
        AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.fecha_vuelo_desde))
                             AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.fecha_vuelo_hasta))
      GROUP BY mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda
    ) a
    JOIN snap s ON s.mercado = a.mercado AND s.fecha = a.fecha_observacion
    WHERE a.tarifa IS NOT NULL
  ),
  competidor AS (
    SELECT c.aerolinea, c.mercado, c.fecha_vuelo, c.tipo_viaje, c.moneda, c.diferencia_pct
    FROM (
      SELECT aerolinea, mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda,
             MEASURE(diferencia_competencia_pct) AS diferencia_pct
      FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
      WHERE  (lower(trim(coalesce(fn_rvn_porcentaje_competitivo.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.tipo_viaje), 'RT')))
        AND  aerolinea <> 'TS'
        AND  fecha_observacion >= date_sub(current_date(), 14)
        AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.fecha_vuelo_desde))
                             AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.fecha_vuelo_hasta))
        AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.aerolinea_codigo) IS NULL
              OR aerolinea = upper(trim(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_porcentaje_competitivo.aerolinea_codigo))))
      GROUP BY aerolinea, mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda
    ) c
    JOIN snap s ON s.mercado = c.mercado AND s.fecha = c.fecha_observacion
  ),
  -- Markets, trip types and currencies in which each competitor quotes in the period.
  presencia AS (
    SELECT DISTINCT aerolinea, mercado, tipo_viaje, moneda FROM competidor
  ),
  fechas AS (
    SELECT p.aerolinea, a.mercado, a.tipo_viaje, a.moneda, a.fecha_observacion,
           ROUND(CAST(c.diferencia_pct AS DOUBLE), 1)                                        AS diferencia_1d,
           CAST(COALESCE(fn_rvn_porcentaje_competitivo.umbral_pct, a.umbral_ruta_pct) AS DOUBLE) AS umbral
    FROM   tailspin a
    JOIN   presencia p ON p.mercado = a.mercado AND p.tipo_viaje = a.tipo_viaje AND p.moneda = a.moneda
    LEFT JOIN competidor c ON c.aerolinea = p.aerolinea AND c.mercado = a.mercado AND c.fecha_vuelo = a.fecha_vuelo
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
  SELECT aerolinea, tipo_viaje, moneda,
         CAST(MIN(fecha_observacion) AS DATE),
         CAST(MAX(fecha_observacion) AS DATE),
         COUNT(DISTINCT mercado),
         COUNT(*),
         COUNT_IF(diferencia_1d IS NULL),
         COUNT_IF(posicion = 'Inferior'),
         COUNT_IF(posicion = 'Igualdad'),
         COUNT_IF(posicion = 'Superior'),
         ROUND(100.0 * COUNT_IF(posicion = 'Inferior') / COUNT(*), 1),
         ROUND(100.0 * COUNT_IF(posicion IN ('Inferior', 'Igualdad')) / COUNT(*), 1),
         MIN(umbral),
         MAX(umbral),
         CASE WHEN fn_rvn_porcentaje_competitivo.umbral_pct IS NULL THEN 'Tabla de umbrales' ELSE 'Indicado por el usuario' END
  FROM   clasificadas
  GROUP BY aerolinea, tipo_viaje, moneda;
