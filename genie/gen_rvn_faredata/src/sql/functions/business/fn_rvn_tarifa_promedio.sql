-- fn_rvn_tarifa_promedio
-- Average minimum fare by market, without mixing currencies or trip types. The
-- fare of each flight date is the minimum across the selected airlines.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_tarifa_promedio(
  fecha_vuelo_desde STRING COMMENT 'Date YYYY-MM-DD. First flight date of the queried period',
  fecha_vuelo_hasta STRING COMMENT 'Date YYYY-MM-DD. Last flight date of the queried period',
  mercados          STRING DEFAULT NULL COMMENT 'Comma-separated markets, e.g. BOG-CTG,BOG-MAD. NULL = all markets',
  aerolinea_codigo  STRING DEFAULT NULL COMMENT 'IATA code of an airline (e.g. TS, LA). NULL = the minimum across all',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  mercado              STRING,
  tipo_viaje           STRING,
  moneda               STRING,
  fecha_datos          DATE,
  tarifa_minima        DOUBLE,
  tarifa_promedio      DOUBLE,
  fechas_con_tarifa    BIGINT,
  mercados_del_grupo   BIGINT,
  promedio_del_grupo   DOUBLE
)
COMMENT 'Average minimum fare by market, trip type and currency over a flight period, with the latest data date of each market. promedio_del_grupo is the average of the markets with the same trip type and the same currency. It never combines currencies: there is no single figure for COP and USD. Use it for: average fare of one route, several or all of them.'
RETURN
  WITH snap AS (
    SELECT mercado, MEASURE(ultimo_snapshot) AS fecha
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_tarifa_promedio.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tarifa_promedio.tipo_viaje), 'RT')))
      AND  fecha_observacion >= date_sub(current_date(), 14)
    GROUP BY mercado
  ),
  diario AS (
    SELECT mercado, fecha_observacion, fecha_vuelo, tipo_viaje, moneda,
           MEASURE(tarifa_minima) AS tarifa
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_tarifa_promedio.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tarifa_promedio.tipo_viaje), 'RT')))
      AND  fecha_observacion >= date_sub(current_date(), 14)
      AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tarifa_promedio.fecha_vuelo_desde))
                           AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tarifa_promedio.fecha_vuelo_hasta))
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tarifa_promedio.mercados) IS NULL
            OR array_contains(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercados(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tarifa_promedio.mercados)), mercado))
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tarifa_promedio.aerolinea_codigo) IS NULL
            OR aerolinea = upper(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tarifa_promedio.aerolinea_codigo)))
    GROUP BY mercado, fecha_observacion, fecha_vuelo, tipo_viaje, moneda
  ),
  por_mercado AS (
    SELECT d.mercado, d.tipo_viaje, d.moneda, s.fecha,
           CAST(MIN(d.tarifa) AS DOUBLE) AS minima,
           CAST(AVG(d.tarifa) AS DOUBLE) AS promedio,
           COUNT(d.tarifa)               AS fechas
    FROM   diario d
    JOIN   snap s ON s.mercado = d.mercado AND s.fecha = d.fecha_observacion
    GROUP BY d.mercado, d.tipo_viaje, d.moneda, s.fecha
  )
  SELECT mercado, tipo_viaje, moneda, CAST(fecha AS DATE), ROUND(minima, 1), ROUND(promedio, 1), fechas,
         COUNT(*) OVER (PARTITION BY tipo_viaje, moneda),
         ROUND(AVG(promedio) OVER (PARTITION BY tipo_viaje, moneda), 1)
  FROM   por_mercado;
