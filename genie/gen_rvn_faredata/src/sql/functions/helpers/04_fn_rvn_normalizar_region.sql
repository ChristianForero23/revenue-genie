-- fn_rvn_normalizar_region
-- Region synonyms and market acronyms (CAM, NAM, SAM, MEX, EUR) to the name used in the data.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_region(region STRING)
RETURNS STRING
COMMENT 'Normalizes a region name to the available values (in Spanish): Sudamérica, Norteamérica, Centroamérica, México, Europa. Accepts Suramérica, Estados Unidos, names without accents and the market acronyms CAM, NAM, SAM, MEX and EUR (for example, CAM-NAM is from Centroamérica to Norteamérica).'
RETURN CASE regexp_replace(translate(lower(region), 'áéíóú', 'aeiou'), '[^a-z]', '')
         WHEN 'sudamerica'    THEN 'Sudamérica'
         WHEN 'suramerica'    THEN 'Sudamérica'
         WHEN 'norteamerica'  THEN 'Norteamérica'
         WHEN 'estadosunidos' THEN 'Norteamérica'
         WHEN 'centroamerica' THEN 'Centroamérica'
         WHEN 'mexico'        THEN 'México'
         WHEN 'europa'        THEN 'Europa'
         WHEN 'cam'           THEN 'Centroamérica'
         WHEN 'nam'           THEN 'Norteamérica'
         WHEN 'sam'           THEN 'Sudamérica'
         WHEN 'mex'           THEN 'México'
         WHEN 'eur'           THEN 'Europa'
         ELSE region END;
