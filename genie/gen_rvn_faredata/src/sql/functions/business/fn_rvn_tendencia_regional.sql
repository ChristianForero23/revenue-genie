-- fn_rvn_tendencia_regional
-- Trend of each airline's minimum fare in the markets of a region, for a flight
-- month. The fare of each data day is the minimum across markets and flight
-- dates; the period is counted back from the latest data date of the region.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_tendencia_regional(
  region_desde      STRING COMMENT 'Origin region: Sudamérica (or Suramérica, South America), Norteamérica (or Estados Unidos, North America), Centroamérica (Central America), México, Europa',
  region_hacia      STRING COMMENT 'Destination region, with the same values as region_desde',
  mes_de_vuelo      STRING COMMENT 'Any date of the queried flight month, e.g. 2026-12-01 for December 2026',
  periodo           STRING DEFAULT '3 meses' COMMENT 'Observation period counted back from the latest data date: semana, 15 dias, mes, 3 meses, semestre or año',
  fecha_datos_desde STRING DEFAULT NULL      COMMENT 'Explicit start of the observation period ("since September" = 2026-09-01). If given, it replaces periodo',
  aerolinea_codigo  STRING DEFAULT NULL      COMMENT 'IATA code of an airline to filter by (e.g. LA, CM, TS). NULL = all',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  aerolinea             STRING,
  tipo_viaje            STRING,
  moneda                STRING,
  dias_con_datos        BIGINT,
  primer_dia_datos      DATE,
  ultimo_dia_datos      DATE,
  tarifa_inicial        DOUBLE,
  tarifa_final          DOUBLE,
  tarifa_minima_periodo DOUBLE,
  tarifa_maxima_periodo DOUBLE,
  variacion_pct         DOUBLE,
  direccion             STRING
)
COMMENT 'Trend of the minimum fare of each airline in the markets of a region for a flight month: fare on the first and last data day of the period, minimum and maximum, % variation and direction (Al alza = up, A la baja = down, Sin cambio = no change). Use it for: how the fare of the competitors evolved, went up or went down in a region over the last week, 15 days, month, 3 months or 6 months.'
RETURN
  WITH ultimo AS (
    SELECT MEASURE(ultimo_snapshot) AS hasta
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_tendencia_regional.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tendencia_regional.tipo_viaje), 'RT')))
      AND  region_origen  = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_region(fn_rvn_tendencia_regional.region_desde)
      AND  region_destino = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_region(fn_rvn_tendencia_regional.region_hacia)
      AND  fecha_observacion >= date_sub(current_date(), 14)
  ),
  ventana AS (
    SELECT hasta,
           COALESCE(to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tendencia_regional.fecha_datos_desde)),
                    ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_inicio_periodo(
                      hasta, COALESCE(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tendencia_regional.periodo), '3 meses'))) AS desde
    FROM ultimo
  ),
  serie AS (
    SELECT aerolinea, fecha_observacion, tipo_viaje, moneda,
           MEASURE(tarifa_minima) AS tarifa
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_tendencia_regional.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tendencia_regional.tipo_viaje), 'RT')))
      AND  region_origen  = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_region(fn_rvn_tendencia_regional.region_desde)
      AND  region_destino = ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_region(fn_rvn_tendencia_regional.region_hacia)
      AND  mes_vuelo = CAST(trunc(to_date(fn_rvn_tendencia_regional.mes_de_vuelo), 'MM') AS DATE)
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tendencia_regional.aerolinea_codigo) IS NULL
            OR aerolinea = upper(trim(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_tendencia_regional.aerolinea_codigo))))
    GROUP BY aerolinea, fecha_observacion, tipo_viaje, moneda
  ),
  resumen AS (
    SELECT s.aerolinea, s.tipo_viaje, s.moneda,
           COUNT(*)                                              AS dias_con_datos,
           MIN(s.fecha_observacion)                              AS primer_dia_datos,
           MAX(s.fecha_observacion)                              AS ultimo_dia_datos,
           CAST(MIN_BY(s.tarifa, s.fecha_observacion) AS DOUBLE) AS tarifa_inicial,
           CAST(MAX_BY(s.tarifa, s.fecha_observacion) AS DOUBLE) AS tarifa_final,
           CAST(MIN(s.tarifa) AS DOUBLE)                         AS tarifa_minima_periodo,
           CAST(MAX(s.tarifa) AS DOUBLE)                         AS tarifa_maxima_periodo
    FROM   serie s
    JOIN   ventana v ON s.fecha_observacion BETWEEN v.desde AND v.hasta
    GROUP BY s.aerolinea, s.tipo_viaje, s.moneda
  )
  SELECT aerolinea, tipo_viaje, moneda, dias_con_datos,
         CAST(primer_dia_datos AS DATE), CAST(ultimo_dia_datos AS DATE),
         ROUND(tarifa_inicial, 1), ROUND(tarifa_final, 1), ROUND(tarifa_minima_periodo, 1), ROUND(tarifa_maxima_periodo, 1),
         ROUND(100 * (tarifa_final - tarifa_inicial) / NULLIF(tarifa_inicial, 0), 1),
         CASE WHEN tarifa_final > tarifa_inicial THEN 'Al alza'
              WHEN tarifa_final < tarifa_inicial THEN 'A la baja'
              ELSE 'Sin cambio' END
  FROM   resumen;
