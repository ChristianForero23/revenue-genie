-- fn_rvn_proteccion_demanda
-- Dates on which a competitor is priced above Tailspin beyond the protection
-- threshold, in short anticipation. The difference is rounded to 1 decimal
-- before it is compared with the threshold, which is the route threshold unless
-- the user gives another one.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_proteccion_demanda(
  mercado_od        STRING COMMENT 'Origin-destination market, e.g. BOG-JFK',
  fecha_vuelo_desde STRING DEFAULT NULL COMMENT 'Date YYYY-MM-DD. First flight date. NULL = from today',
  fecha_vuelo_hasta STRING DEFAULT NULL COMMENT 'Date YYYY-MM-DD. Last flight date. NULL = no limit (short anticipation already bounds the dates)',
  aerolinea_codigo  STRING DEFAULT NULL COMMENT 'IATA code of a competitor to filter by (e.g. LA, CM). NULL = all',
  umbral_pct        DOUBLE DEFAULT NULL COMMENT 'Protection threshold given by the user, in percentage points (10 = 10 %). NULL = the route threshold in the thresholds table',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  competidor            STRING,
  nombre_aerolinea      STRING,
  fecha_vuelo           DATE,
  fecha_datos           DATE,
  tipo_viaje            STRING,
  moneda                STRING,
  tarifa_tailspin        DOUBLE,
  tarifa_competidor     DOUBLE,
  diferencia_pct        DOUBLE,
  umbral_proteccion_pct DOUBLE,
  origen_umbral         STRING
)
COMMENT 'Flight dates on which each competitor has a minimum fare above the Tailspin fare beyond the protection threshold (protects demand), in short booking anticipation and with the latest data date of the market. diferencia_pct = how much more the competitor charges than TS, rounded to 1 decimal before it is compared with the threshold (the route threshold or the one given by the user in umbral_pct). Use it for: which periods my competitors protect, who charges much more than us and on which dates.'
RETURN
  WITH snap AS (
    SELECT MEASURE(ultimo_snapshot) AS fecha
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_proteccion_demanda.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.tipo_viaje), 'RT')))
      AND  mercado = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.mercado_od))
      AND  fecha_observacion >= date_sub(current_date(), 14)
  ),
  competidores AS (
    SELECT aerolinea, nombre_aerolinea, fecha_vuelo, fecha_observacion, tipo_viaje, moneda,
           MEASURE(tarifa_minima_tailspin)     AS tarifa_tailspin,
           MEASURE(tarifa_minima_competencia) AS tarifa_competidor,
           MEASURE(diferencia_proteccion_pct) AS diferencia_pct,
           MEASURE(umbral_proteccion_pct)     AS umbral_ruta_pct
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_proteccion_demanda.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.tipo_viaje), 'RT')))
      AND  mercado = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.mercado_od))
      AND  aerolinea <> 'TS'
      AND  segmento_anticipacion = 'Corta'
      AND  fecha_observacion >= date_sub(current_date(), 14)
      AND  fecha_vuelo >= COALESCE(to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.fecha_vuelo_desde)), current_date())
      AND  (to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.fecha_vuelo_hasta)) IS NULL
            OR fecha_vuelo <= to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.fecha_vuelo_hasta)))
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.aerolinea_codigo) IS NULL
            OR aerolinea = upper(trim(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_proteccion_demanda.aerolinea_codigo))))
    GROUP BY aerolinea, nombre_aerolinea, fecha_vuelo, fecha_observacion, tipo_viaje, moneda
  ),
  clasificados AS (
    SELECT c.*,
           ROUND(CAST(c.diferencia_pct AS DOUBLE), 1) AS diferencia_1d,
           CAST(COALESCE(fn_rvn_proteccion_demanda.umbral_pct, c.umbral_ruta_pct) AS DOUBLE) AS umbral
    FROM   competidores c
  )
  SELECT c.aerolinea, c.nombre_aerolinea,
         CAST(c.fecha_vuelo AS DATE), CAST(c.fecha_observacion AS DATE),
         c.tipo_viaje, c.moneda,
         ROUND(CAST(c.tarifa_tailspin AS DOUBLE), 1), ROUND(CAST(c.tarifa_competidor AS DOUBLE), 1),
         c.diferencia_1d,
         c.umbral,
         CASE WHEN fn_rvn_proteccion_demanda.umbral_pct IS NULL THEN 'Tabla de umbrales' ELSE 'Indicado por el usuario' END
  FROM   clasificados c
  JOIN   snap s ON c.fecha_observacion = s.fecha
  WHERE  c.diferencia_1d > c.umbral;
