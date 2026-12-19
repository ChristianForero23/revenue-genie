-- fn_rvn_variacion_precio
-- Minimum fare variation by flight date and airline in a market, between the
-- first and last data day of the period.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_variacion_precio(
  mercado_od        STRING COMMENT 'Origin-destination market, e.g. BOG-MAD',
  fecha_vuelo_desde STRING COMMENT 'Date YYYY-MM-DD. First queried flight date',
  fecha_vuelo_hasta STRING COMMENT 'Date YYYY-MM-DD. Last queried flight date',
  periodo           STRING DEFAULT 'mes' COMMENT 'Data period counted back from the latest data date of the market: semana, 15 dias, mes, 3 meses',
  fecha_datos_desde STRING DEFAULT NULL  COMMENT 'Explicit first data day ("since November 1"). If given, it replaces periodo',
  fecha_datos_hasta STRING DEFAULT NULL  COMMENT 'Explicit last data day ("between the data of November 1 and November 6"). NULL = the latest of the market',
  aerolinea_codigo  STRING DEFAULT NULL  COMMENT 'IATA code of the airline. "My fare", "we raised", "our price" = TS. NULL = all airlines',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  fecha_vuelo      DATE,
  aerolinea        STRING,
  tipo_viaje       STRING,
  moneda           STRING,
  primer_dia_datos DATE,
  ultimo_dia_datos DATE,
  tarifa_inicial   DOUBLE,
  tarifa_final     DOUBLE,
  variacion_pct    DOUBLE,
  direccion        STRING
)
COMMENT 'By flight date, airline, trip type and currency in a market: fare on the first and last data day of the period, % variation and direction (Al alza = up, A la baja = down, Sin cambio = no change). Use it for: how much my fare or the competition fare changed, whether we raised or lowered the price, for some flight dates.'
RETURN
  WITH ultimo AS (
    SELECT MEASURE(ultimo_snapshot) AS fecha
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_variacion_precio.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.tipo_viaje), 'RT')))
      AND  mercado = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.mercado_od))
      AND  fecha_observacion >= date_sub(current_date(), 14)
  ),
  ventana AS (
    SELECT COALESCE(to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.fecha_datos_hasta)), fecha) AS hasta,
           COALESCE(to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.fecha_datos_desde)),
                    ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_inicio_periodo(
                      COALESCE(to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.fecha_datos_hasta)), fecha),
                      COALESCE(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.periodo), 'mes'))) AS desde
    FROM ultimo
  ),
  diario AS (
    SELECT fecha_vuelo, aerolinea, tipo_viaje, moneda, fecha_observacion,
           MEASURE(tarifa_minima) AS tarifa
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_variacion_precio.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.tipo_viaje), 'RT')))
      AND  mercado = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.mercado_od))
      AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.fecha_vuelo_desde))
                           AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.fecha_vuelo_hasta))
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.aerolinea_codigo) IS NULL
            OR aerolinea = upper(trim(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_variacion_precio.aerolinea_codigo))))
    GROUP BY fecha_vuelo, aerolinea, tipo_viaje, moneda, fecha_observacion
  ),
  variacion AS (
    SELECT d.fecha_vuelo, d.aerolinea, d.tipo_viaje, d.moneda,
           MIN(d.fecha_observacion)                              AS primer_dia_datos,
           MAX(d.fecha_observacion)                              AS ultimo_dia_datos,
           CAST(MIN_BY(d.tarifa, d.fecha_observacion) AS DOUBLE) AS tarifa_inicial,
           CAST(MAX_BY(d.tarifa, d.fecha_observacion) AS DOUBLE) AS tarifa_final
    FROM   diario d
    JOIN   ventana w ON d.fecha_observacion BETWEEN w.desde AND w.hasta
    GROUP BY d.fecha_vuelo, d.aerolinea, d.tipo_viaje, d.moneda
  )
  SELECT CAST(fecha_vuelo AS DATE), aerolinea, tipo_viaje, moneda,
         CAST(primer_dia_datos AS DATE), CAST(ultimo_dia_datos AS DATE),
         ROUND(tarifa_inicial, 1), ROUND(tarifa_final, 1),
         ROUND(100 * (tarifa_final - tarifa_inicial) / NULLIF(tarifa_inicial, 0), 1),
         CASE WHEN tarifa_inicial IS NULL OR tarifa_final IS NULL OR tarifa_inicial = 0 THEN NULL
              WHEN tarifa_final > tarifa_inicial THEN 'Al alza'
              WHEN tarifa_final < tarifa_inicial THEN 'A la baja'
              ELSE 'Sin cambio' END
  FROM   variacion;
