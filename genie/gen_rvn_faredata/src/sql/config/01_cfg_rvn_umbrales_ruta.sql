-- =============================================================================
-- cfg_rvn_umbrales_ruta · Thresholds by route for the competitive position
--
-- One row per route of routes.csv; values in decimals (0.03 = 3 %). Read by
-- dya_fac_rvn_faredata_metric_vw. Each run replaces the table contents.
--
--   umbral_competitividad  Above +value the TS fare is Superior to the competition,
--                          below -value Inferior, within the band Igualdad.
--   umbral_proteccion      Competitor premium over TS from which it protects
--                          demand. NULL: protege_demanda returns NULL.
--
-- The rows are generated from routes.csv when rendering. To add
-- or remove a route, or change a threshold, edit only that file.
-- =============================================================================

CREATE OR REPLACE TABLE ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_umbrales_ruta (
  ruta                   STRING        NOT NULL COMMENT 'OD route code without hyphen (BOGMAD). One row for each of the ${routes_count} routes of the model',
  umbral_competitividad  DECIMAL(5,4)           COMMENT 'Competitiveness threshold as a decimal (0.03 = 3 %): beyond + this value the TS fare is Superior to the competition, beyond − this value it is Inferior and within ± this value there is Igualdad. NULL = not defined',
  umbral_proteccion      DECIMAL(5,4)           COMMENT 'Percentage above the TS minimum fare from which a competitor protects demand, as a decimal. NULL = not defined',
  observaciones          STRING                 COMMENT 'Source of or comment on the values',
  actualizado_en         TIMESTAMP              COMMENT 'Date of the last update of the row',
  CONSTRAINT pk_cfg_rvn_umbrales_ruta PRIMARY KEY (ruta)
)
COMMENT 'Competitiveness and demand protection thresholds by route, defined by Revenue Management. One row for each of the ${routes_count} routes of the model.';

INSERT INTO ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_umbrales_ruta
SELECT ruta,
       CAST(competitividad AS DECIMAL(5,4)) AS umbral_competitividad,
       CAST(proteccion AS DECIMAL(5,4))     AS umbral_proteccion,
       concat(CASE WHEN domestica THEN 'Ruta doméstica' ELSE 'Ruta internacional' END,
              ': competitividad ', CAST(competitividad * 100 AS INT), ' %, protección ',
              CAST(proteccion * 100 AS INT), ' % (RM, 19-nov-2026).') AS observaciones,
       current_timestamp()                  AS actualizado_en
FROM VALUES
${routes_thresholds_values}
  AS r(ruta, domestica, competitividad, proteccion);
