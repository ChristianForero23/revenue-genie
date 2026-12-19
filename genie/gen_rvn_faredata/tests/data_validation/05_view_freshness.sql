-- The latest data date of the materialized view must be the one of Gold. Expected: al_dia = true.

-- @query frescura
SELECT v.fecha_vista, g.fecha_gold, v.fecha_vista = g.fecha_gold AS al_dia
FROM  (SELECT MAX(ObsDate) AS fecha_vista FROM ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_mv) v
CROSS JOIN (
  SELECT MAX(ObsDate) AS fecha_gold
  FROM   ${wf_catalog_gold}.${wf_schema_gold}.${wf_table_fares}
  WHERE  Price > 0
    AND  CONCAT(Org, Dst) IN (SELECT ruta FROM ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_umbrales_ruta)
) g
