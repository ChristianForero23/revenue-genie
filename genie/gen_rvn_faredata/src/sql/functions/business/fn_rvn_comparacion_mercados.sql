-- fn_rvn_comparacion_mercados
-- Minimum fare by airline in several markets.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_comparacion_mercados(
  mercados          STRING COMMENT 'Comma-separated markets, e.g. BOG-LIM,BOG-EZE',
  fecha_vuelo_desde STRING COMMENT 'Date YYYY-MM-DD. First flight date of the queried period',
  fecha_vuelo_hasta STRING COMMENT 'Date YYYY-MM-DD. Last flight date of the queried period',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  mercado            STRING,
  origen             STRING,
  destino            STRING,
  aerolinea          STRING,
  tipo_viaje         STRING,
  moneda             STRING,
  fecha_datos        DATE,
  tarifa_minima      DOUBLE,
  fecha_vuelo_minima DATE,
  fechas_con_tarifa  BIGINT
)
COMMENT 'By market, airline, trip type and currency: minimum fare of the flight period, the flight date on which it occurs and how many dates have a fare, with the latest data date of each market. Use it to compare airline fares between two or more markets.'
RETURN
  WITH snap AS (
    SELECT mercado, MEASURE(ultimo_snapshot) AS fecha
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_comparacion_mercados.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_comparacion_mercados.tipo_viaje), 'RT')))
      AND  array_contains(
             ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercados(fn_rvn_comparacion_mercados.mercados),
             mercado)
      AND  fecha_observacion >= date_sub(current_date(), 14)
    GROUP BY mercado
  ),
  diario AS (
    SELECT mercado, origen, destino, aerolinea, fecha_observacion, fecha_vuelo,
           tipo_viaje, moneda, MEASURE(tarifa_minima) AS tarifa
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_comparacion_mercados.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_comparacion_mercados.tipo_viaje), 'RT')))
      AND  array_contains(
             ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercados(fn_rvn_comparacion_mercados.mercados),
             mercado)
      AND  fecha_observacion >= date_sub(current_date(), 14)
      AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_comparacion_mercados.fecha_vuelo_desde))
                           AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_comparacion_mercados.fecha_vuelo_hasta))
    GROUP BY mercado, origen, destino, aerolinea, fecha_observacion, fecha_vuelo, tipo_viaje, moneda
  )
  SELECT d.mercado, d.origen, d.destino, d.aerolinea, d.tipo_viaje, d.moneda,
         CAST(d.fecha_observacion AS DATE),
         ROUND(CAST(MIN(d.tarifa) AS DOUBLE), 1),
         CAST(MIN_BY(d.fecha_vuelo, d.tarifa) AS DATE),
         COUNT(d.tarifa)
  FROM   diario d
  JOIN   snap s ON s.mercado = d.mercado AND s.fecha = d.fecha_observacion
  GROUP BY d.mercado, d.origen, d.destino, d.aerolinea, d.tipo_viaje, d.moneda, d.fecha_observacion;
