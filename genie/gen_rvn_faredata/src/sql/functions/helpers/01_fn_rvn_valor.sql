-- fn_rvn_valor
-- Text that means 'no value' (NULL, '', todos) becomes NULL in optional parameters.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor(valor STRING)
RETURNS STRING
COMMENT 'Returns NULL when the parameter is empty or a text that means no value (NULL, None, todos, todas, all). This way optional parameters accept both NULL and its text form.'
RETURN CASE WHEN valor IS NULL
              OR lower(trim(valor)) IN ('', 'null', 'none', 'todos', 'todas', 'all', 'n/a')
            THEN NULL ELSE trim(valor) END;
