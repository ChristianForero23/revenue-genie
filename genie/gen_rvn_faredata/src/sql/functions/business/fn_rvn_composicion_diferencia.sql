-- fn_rvn_composicion_diferencia
-- Splits the difference between the TS minimum fare and the competition's into the
-- part due to taxes and the part due to the base fare, by market, trip type and
-- currency, with a row for all the selected markets together.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_composicion_diferencia(
  fecha_vuelo_desde STRING COMMENT 'Date YYYY-MM-DD. First flight date of the queried period',
  fecha_vuelo_hasta STRING COMMENT 'Date YYYY-MM-DD. Last flight date of the queried period',
  mercados          STRING DEFAULT NULL COMMENT 'Comma-separated markets, e.g. BOG-LIM,BOG-CUN. NULL = all markets',
  gerencia          STRING DEFAULT NULL COMMENT 'RM management unit: CAM, DOMESTIC, EUR, NAM, NSAM or SSAM. NULL = all',
  aerolinea_codigo  STRING DEFAULT NULL COMMENT 'IATA code of a competitor (e.g. LA, CM). NULL = the minimum of the whole competition',
  tipo_viaje        STRING DEFAULT 'RT' COMMENT 'Trip type: RT (round trip, default) or OW (one way). Todos = both'
)
RETURNS TABLE (
  mercado                   STRING,
  tipo_viaje                STRING,
  moneda                    STRING,
  fecha_datos_desde         DATE,
  fecha_datos_hasta         DATE,
  fechas_comparadas         BIGINT,
  tarifa_tailspin            DOUBLE,
  tarifa_competencia        DOUBLE,
  tax_tailspin               DOUBLE,
  tax_competencia           DOUBLE,
  diferencia_total          DOUBLE,
  diferencia_tax            DOUBLE,
  diferencia_tarifa_base    DOUBLE,
  peso_tax_pct              DOUBLE,
  peso_tarifa_base_pct      DOUBLE
)
COMMENT 'How much of the difference between the Tailspin minimum fare and the competition minimum fare is due to taxes and how much to the base fare (fare without taxes), with the latest data date of each market. Average values by flight date in the currency of the row: diferencia_total = diferencia_tax + diferencia_tarifa_base; positive = Tailspin above. peso_tax_pct and peso_tarifa_base_pct split the size of the difference between both parts and add up to 100. The row with mercado = Todos summarizes the selected markets with the same trip type and currency.'
RETURN
  WITH snap AS (
    SELECT mercado, MEASURE(ultimo_snapshot) AS fecha
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_composicion_diferencia.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.tipo_viaje), 'RT')))
      AND  fecha_observacion >= date_sub(current_date(), 14)
    GROUP BY mercado
  ),
  puntos AS (
    SELECT mercado, fecha_observacion, fecha_vuelo, tipo_viaje, moneda,
           MEASURE(tarifa_minima_tailspin)     AS tarifa_av,
           MEASURE(tarifa_minima_competencia) AS tarifa_comp,
           MEASURE(tax_tailspin)               AS tax_av,
           MEASURE(tax_competencia)           AS tax_comp
    FROM   ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
    WHERE  (lower(trim(coalesce(fn_rvn_composicion_diferencia.tipo_viaje, ''))) IN ('todos', 'todas', 'ambos', 'all') OR tipo_viaje = upper(coalesce(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.tipo_viaje), 'RT')))
      AND  fecha_observacion >= date_sub(current_date(), 14)
      AND  fecha_vuelo BETWEEN to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.fecha_vuelo_desde))
                           AND to_date(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.fecha_vuelo_hasta))
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.mercados) IS NULL
            OR array_contains(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercados(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.mercados)), mercado))
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.gerencia) IS NULL
            OR gerencia = upper(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.gerencia)))
      AND  (${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.aerolinea_codigo) IS NULL
            OR aerolinea = upper(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(fn_rvn_composicion_diferencia.aerolinea_codigo)))
    GROUP BY mercado, fecha_observacion, fecha_vuelo, tipo_viaje, moneda
  ),
  ultimos AS (
    SELECT p.*
    FROM   puntos p
    JOIN   snap s ON s.mercado = p.mercado AND s.fecha = p.fecha_observacion
    WHERE  p.tarifa_av IS NOT NULL AND p.tarifa_comp IS NOT NULL
  ),
  resumen AS (
    SELECT coalesce(mercado, 'Todos')           AS mercado,
           tipo_viaje, moneda,
           MIN(fecha_observacion)               AS desde,
           MAX(fecha_observacion)               AS hasta,
           COUNT(*)                             AS fechas,
           AVG(tarifa_av)                       AS tarifa_av,
           AVG(tarifa_comp)                     AS tarifa_comp,
           AVG(tax_av)                          AS tax_av,
           AVG(tax_comp)                        AS tax_comp,
           AVG(tarifa_av - tarifa_comp)         AS dif_total,
           AVG(tax_av - tax_comp)               AS dif_tax,
           AVG((tarifa_av - tax_av) - (tarifa_comp - tax_comp)) AS dif_base
    FROM   ultimos
    GROUP BY GROUPING SETS ((mercado, tipo_viaje, moneda), (tipo_viaje, moneda))
  )
  SELECT mercado, tipo_viaje, moneda, CAST(desde AS DATE), CAST(hasta AS DATE), fechas,
         ROUND(tarifa_av, 1), ROUND(tarifa_comp, 1), ROUND(tax_av, 1), ROUND(tax_comp, 1),
         ROUND(dif_total, 1), ROUND(dif_tax, 1), ROUND(dif_base, 1),
         ROUND(100 * abs(dif_tax)  / NULLIF(abs(dif_tax) + abs(dif_base), 0), 1),
         ROUND(100 * abs(dif_base) / NULLIF(abs(dif_tax) + abs(dif_base), 0), 1)
  FROM   resumen;
