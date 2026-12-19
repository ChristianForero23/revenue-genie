-- fn_rvn_posicion_competitiva_od
-- Tailspin competitive position by flight date in a market. The difference is
-- rounded to 1 decimal before it is compared with the threshold, which is the
-- route threshold unless the user gives another one.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_posicion_competitiva_od(
  mercado_od        STRING COMMENT 'Origin-destination market, e.g. BOG-CTG (also accepts BOGCTG)',
  fecha_vuelo_desde STRING COMMENT 'Date YYYY-MM-DD. First flight date of the queried period',
  fecha_vuelo_hasta STRING COMMENT 'Date YYYY-MM-DD. Last flight date of the queried period',
  posiciones        STRING DEFAULT NULL COMMENT 'Comma-separated positions to show: Superior, Igualdad, Inferior. "Expensive or cheap", "very expensive or very cheap" or "uncompetitive" = Superior,Inferior. NULL = all',
  umbral_pct        DOUBLE DEFAULT NULL COMMENT 'Competitiveness threshold given by the user, in percentage points (2 = 2 %). NULL = the route threshold in the thresholds table',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  mercado                   STRING,
  fecha_vuelo               DATE,
  fecha_datos               DATE,
  tipo_viaje                STRING,
  moneda                    STRING,
  tarifa_tailspin            DOUBLE,
  tarifa_competencia        DOUBLE,
  diferencia_pct            DOUBLE,
  umbral_competitividad_pct DOUBLE,
  origen_umbral             STRING,
  posicion                  STRING,
  fechas_en_esta_posicion   BIGINT
)
COMMENT 'Position of the Tailspin minimum fare against the minimum fare of the whole competition, by flight date, trip type and currency, on the latest data date of the market. posicion has three levels based on the competitiveness threshold (the route threshold, 3 % international and 1 % domestic, or the one given by the user in umbral_pct): Superior (TS more expensive than the competition), Igualdad (within the threshold) and Inferior (TS cheaper). The difference is rounded to 1 decimal before it is compared with the threshold; origen_umbral says where the threshold came from. "Expensive", "very expensive" or "uncompetitive" = Superior, "cheap" or "very cheap" = Inferior. fechas_en_esta_posicion gives how many dates there are in each position. Use it for: on which dates we are expensive, cheap, tied or uncompetitive in a market.'
RETURN
  WITH snap AS (
    SELECT MEASURE(ultimo_snapshot) AS fecha
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_posicion_competitiva_od.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_posicion_competitiva_od.tipo_viaje), 'RT')))
      AND  mercado = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_posicion_competitiva_od.mercado_od))
      AND  fecha_observacion >= date_sub(current_date(), 14)
  ),
  posicion AS (
    SELECT mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda,
           MEASURE(tarifa_minima_tailspin)      AS tarifa_tailspin,
           MEASURE(tarifa_minima_competencia)  AS tarifa_competencia,
           MEASURE(diferencia_competencia_pct) AS diferencia_pct,
           MEASURE(umbral_competitividad_pct)  AS umbral_ruta_pct
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_posicion_competitiva_od.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_posicion_competitiva_od.tipo_viaje), 'RT')))
      AND  mercado = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_posicion_competitiva_od.mercado_od))
      AND  fecha_observacion >= date_sub(current_date(), 14)
      AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_posicion_competitiva_od.fecha_vuelo_desde))
                           AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_posicion_competitiva_od.fecha_vuelo_hasta))
    GROUP BY mercado, fecha_vuelo, fecha_observacion, tipo_viaje, moneda
  ),
  clasificada AS (
    SELECT p.*,
           ROUND(CAST(p.diferencia_pct AS DOUBLE), 1) AS diferencia_1d,
           CAST(COALESCE(fn_rvn_posicion_competitiva_od.umbral_pct, p.umbral_ruta_pct) AS DOUBLE) AS umbral
    FROM   posicion p
  ),
  con_posicion AS (
    SELECT c.*,
           CASE WHEN c.diferencia_1d IS NULL THEN NULL
                WHEN c.umbral IS NULL THEN 'Sin umbral definido'
                WHEN c.diferencia_1d >  c.umbral THEN 'Superior'
                WHEN c.diferencia_1d < -c.umbral THEN 'Inferior'
                ELSE 'Igualdad' END AS posicion
    FROM   clasificada c
  )
  SELECT p.mercado,
         CAST(p.fecha_vuelo AS DATE),
         CAST(p.fecha_observacion AS DATE),
         p.tipo_viaje,
         p.moneda,
         ROUND(CAST(p.tarifa_tailspin AS DOUBLE), 1),
         ROUND(CAST(p.tarifa_competencia AS DOUBLE), 1),
         p.diferencia_1d,
         p.umbral,
         CASE WHEN fn_rvn_posicion_competitiva_od.umbral_pct IS NULL THEN 'Tabla de umbrales' ELSE 'Indicado por el usuario' END,
         p.posicion,
         COUNT(*) OVER (PARTITION BY p.tipo_viaje, p.moneda, p.posicion)
  FROM   con_posicion p
  JOIN   snap s ON p.fecha_observacion = s.fecha
  WHERE  p.posicion IS NOT NULL
    AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_posicion_competitiva_od.posiciones) IS NULL
          OR array_contains(
               transform(split(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_posicion_competitiva_od.posiciones), ','),
                         x -> lower(trim(x))),
               lower(p.posicion)));
