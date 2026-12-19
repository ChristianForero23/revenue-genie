-- =============================================================================
-- Access of the analysts group to the objects of the product
--
-- USE CATALOG and USE SCHEMA are granted by the owner of the catalog, and CAN USE
-- on the warehouse by its administrator: they are not in this file.
-- =============================================================================

GRANT SELECT ON VIEW ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_comparacion_mercados TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_composicion_diferencia TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_evolucion_domestica TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_frente_a_competidor TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_inicio_periodo TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercado TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_mercados TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_normalizar_region TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_porcentaje_competitivo TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_posicion_competitiva_od TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_proteccion_demanda TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_tarifa_promedio TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_tendencia_regional TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_valor TO `${wf_group_analysts}`;
GRANT EXECUTE ON FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_variacion_precio TO `${wf_group_analysts}`;
