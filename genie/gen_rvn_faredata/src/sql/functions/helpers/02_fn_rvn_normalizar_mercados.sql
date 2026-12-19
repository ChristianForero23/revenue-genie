-- fn_rvn_normalizar_mercados
-- Comma separated markets to the standard format; error if any is not an available route.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercados(mercados STRING)
RETURNS ARRAY<STRING>
COMMENT 'Normalizes a comma-separated list of markets to the standard format (BOG-CTG) and checks that they are available routes in the defined direction, according to cfg_rvn_umbrales_ruta. Error if any of them is not. NULL if the list is NULL.'
RETURN (
  SELECT CASE WHEN l IS NULL THEN NULL
              WHEN forall(l, x -> array_contains(rutas, replace(x, '-', ''))) THEN l
              ELSE raise_error(concat('Route without available information: ', array_join(l, ', '),
                   '. Information exists only for the defined routes, each in one direction. Report that there is no information for that route and do not query another one.'))
         END
  FROM (SELECT transform(split(mercados, ','),
                         m -> concat(substr(upper(regexp_replace(m, '[^A-Za-z]', '')), 1, 3), '-',
                                     substr(upper(regexp_replace(m, '[^A-Za-z]', '')), 4))) AS l,
               (SELECT collect_set(u.ruta) FROM ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_umbrales_ruta u) AS rutas));
