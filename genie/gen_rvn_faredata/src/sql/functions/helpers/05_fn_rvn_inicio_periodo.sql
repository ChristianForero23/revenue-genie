-- fn_rvn_inicio_periodo
-- Start date of an observation period, counted back from its end date.

CREATE OR REPLACE FUNCTION ${wf_catalog_semantic}.${wf_schema_semantic}.fn_rvn_inicio_periodo(fecha_fin DATE, periodo STRING)
RETURNS DATE
COMMENT 'Start of a period of data dates counted back from fecha_fin: semana = 7 days, 15 dias = 15 days, mes = 1 calendar month, 3 meses = 3 months, semestre = 6 months, año = 12 months. Error if the period is not recognized.'
RETURN CASE regexp_replace(translate(lower(periodo), 'áéíóúñ', 'aeioun'), '[^a-z0-9]', '')
         WHEN 'semana'    THEN date_sub(fecha_fin, 7)
         WHEN '7dias'     THEN date_sub(fecha_fin, 7)
         WHEN '15dias'    THEN date_sub(fecha_fin, 15)
         WHEN 'quincena'  THEN date_sub(fecha_fin, 15)
         WHEN 'mes'       THEN add_months(fecha_fin, -1)
         WHEN '1mes'      THEN add_months(fecha_fin, -1)
         WHEN '3meses'    THEN add_months(fecha_fin, -3)
         WHEN 'trimestre' THEN add_months(fecha_fin, -3)
         WHEN 'semestre'  THEN add_months(fecha_fin, -6)
         WHEN '6meses'    THEN add_months(fecha_fin, -6)
         WHEN 'ano'       THEN add_months(fecha_fin, -12)
         ELSE CAST(raise_error('unrecognized periodo: use semana, 15 dias, mes, 3 meses, semestre or año') AS DATE)
       END;
