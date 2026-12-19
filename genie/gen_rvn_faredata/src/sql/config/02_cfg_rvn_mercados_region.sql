-- =============================================================================
-- cfg_rvn_mercados_region · Region and management of each market
--
-- One row per route of routes.csv. Read by dya_fac_rvn_faredata_mv, which takes the
-- routes and the market type from here, and by dya_fac_rvn_faredata_metric_vw.
-- Each run replaces the table contents.
--
--   region_origen, region_destino  RM region of each airport (REGION_RM of the
--                                  locations dimension) with its Spanish name.
--   gerencia                       RM management of the market (RM, 19-nov-2026).
--                                  DOMESTIC also defines the domestic routes.
--
-- The rows are generated from routes.csv when rendering.
-- =============================================================================

CREATE OR REPLACE TABLE ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_mercados_region (
  origen          STRING NOT NULL COMMENT 'Origin airport (IATA)',
  destino         STRING NOT NULL COMMENT 'Destination airport (IATA)',
  region_origen   STRING          COMMENT 'RM region of the origin airport: Sudamérica (South America), Norteamérica (North America), Centroamérica (Central America), México or Europa (Europe)',
  region_destino  STRING          COMMENT 'RM region of the destination airport: Sudamérica (South America), Norteamérica (North America), Centroamérica (Central America), México or Europa (Europe)',
  gerencia        STRING          COMMENT 'RM management unit responsible for the market: CAM, DOMESTIC, EUR, NAM, NSAM or SSAM',
  actualizado_en  TIMESTAMP       COMMENT 'Date of the last update of the row',
  CONSTRAINT pk_cfg_rvn_mercados_region PRIMARY KEY (origen, destino)
)
COMMENT 'Origin region, destination region and Revenue Management management unit of each of the ${routes_count} routes of the model.';

INSERT INTO ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_mercados_region
SELECT origen, destino, region_origen, region_destino,
       gerencia,
       current_timestamp()  AS actualizado_en
FROM VALUES
${routes_regions_values}
  AS r(origen, destino, region_origen, region_destino, gerencia);
