-- =============================================================================
-- dya_fac_rvn_faredata_mv · Faredata fares at the grain of the metric view, precomputed
--
-- Filters Gold to Price > 0 and to the routes of cfg_rvn_mercados_region, groups
-- it by airline, market, point of sale, flight date, observation date, trip type
-- and currency, and adds tarifa_min_av and tax_min_av, the TS minimum fare of the
-- same point and its tax. tax_min is the tax of the minimum fare (Price includes
-- it); hora_observacion is the latest observation time of the group.
-- Thresholds, regions and managements are joined in the metric view, so their
-- changes apply without waiting for the refresh.
--
-- Refreshed when a source changes, at most every 15 minutes. The owner is whoever
-- creates it. Depends on cfg_rvn_mercados_region.
-- =============================================================================

CREATE OR REPLACE MATERIALIZED VIEW ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_mv
CLUSTER BY (ObsDate, ruta)
COMMENT 'Faredata minimum fare by airline, market, point of sale, flight date, observation date, trip type and currency, with its tax, the latest observation time and the Tailspin minimum fare of the same point with its tax. Only the ${routes_count} routes of the Revenue Management model. Source of the metric view dya_fac_rvn_faredata_metric_vw.'
TRIGGER ON UPDATE AT MOST EVERY INTERVAL 15 MINUTES
AS
SELECT p.*,
       MIN(CASE WHEN p.Carrier = 'TS' THEN p.tarifa_min END)
         OVER (PARTITION BY p.Org, p.Dst, p.Pos, p.DepDate, p.ObsDate, p.tipo_viaje, p.Currency) AS tarifa_min_av,
       MIN(CASE WHEN p.Carrier = 'TS' THEN p.tax_min END)
         OVER (PARTITION BY p.Org, p.Dst, p.Pos, p.DepDate, p.ObsDate, p.tipo_viaje, p.Currency) AS tax_min_av
FROM (
  SELECT t.Carrier,
         MIN(replace(t.Source, ' (Fare Family)', ''))        AS nombre_aerolinea,
         t.Org,
         t.Dst,
         CONCAT(t.Org, t.Dst)                                 AS ruta,
         CASE WHEN r.gerencia = 'DOMESTIC'
              THEN 'Doméstico' ELSE 'Internacional' END          AS tipo_mercado,
         t.Pos,
         t.DepDate,
         t.ObsDate,
         MAX(t.ObsTime)                                       AS hora_observacion,
         CASE WHEN t.Price = t.PriceOut THEN 'OW' ELSE 'RT' END AS tipo_viaje,
         t.Currency,
         MIN(t.Price)                                         AS tarifa_min,
         MIN(named_struct('price', t.Price, 'tax', t.Tax)).tax AS tax_min,
         MIN(t.PriceUSD)                                      AS tarifa_min_usd,
         MIN(t.PriceCOP)                                      AS tarifa_min_cop,
         COUNT(*)                                             AS registros
  FROM   ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares} t
  JOIN   ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_mercados_region r
    ON   r.origen = t.Org AND r.destino = t.Dst
  WHERE  t.Price > 0
  GROUP BY t.Carrier, t.Org, t.Dst, r.gerencia, t.Pos, t.DepDate, t.ObsDate,
           CASE WHEN t.Price = t.PriceOut THEN 'OW' ELSE 'RT' END, t.Currency
) p;
