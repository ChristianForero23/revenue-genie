-- fn_rvn_normalizar_mercado
-- One market to the standard format: BOGCTG, bog-ctg, BOG CTG -> BOG-CTG.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado(mercado_od STRING)
RETURNS STRING
COMMENT 'Normalizes a market to the standard format (BOG-CTG). Accepts BOGCTG, bog-ctg or BOG CTG. Error if the route is not available in the defined direction.'
RETURN element_at(${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercados(mercado_od), 1);
