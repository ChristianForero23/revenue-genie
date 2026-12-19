-- =============================================================================
-- dya_fac_rvn_faredata_metric_vw · Minimum Faredata fares by market
--
-- Grain: airline, market, point of sale, flight date, observation date
-- (snapshot), trip type and currency.
--
-- Depends on dya_fac_rvn_faredata_mv, cfg_rvn_umbrales_ruta and
-- cfg_rvn_mercados_region. Thresholds, region and management are joined in the
-- source query and not in the joins section: there, a measure that combines
-- tables fails unless grouped by airline (SCALAR_SUBQUERY_TOO_MANY_ROWS).
--
-- Compare only fares of the same currency and trip type. Thresholds only make
-- sense grouped by route or market. The latest snapshot is computed by market,
-- because not every route is captured every day. Price includes taxes: the base
-- fare is the fare minus its tax.
-- =============================================================================

CREATE OR REPLACE VIEW ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_metric_vw
WITH METRICS
LANGUAGE YAML
AS $$
version: 1.1
comment: >-
  Minimum available Faredata fare by airline, market (origin-destination),
  point of sale, flight date, observation date (snapshot), trip type
  (OW/RT) and currency. One record equals one Pharos point. Only the routes
  defined by Revenue Management. Daily load. Currency USD, except the domestic
  markets of Colombia in COP: always compare within the same currency and
  the same trip type. The fare includes taxes; the base fare is the fare
  minus its tax.

source: |
  SELECT b.*,
         u.umbral_competitividad,
         u.umbral_proteccion,
         m.region_origen,
         m.region_destino,
         m.gerencia
  FROM ${wf_catalog_semantic}.${wf_schema_semantic}.dya_fac_rvn_faredata_mv b
  LEFT JOIN ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_umbrales_ruta u
    ON u.ruta = b.ruta
  LEFT JOIN ${wf_catalog_semantic}.${wf_schema_semantic}.cfg_rvn_mercados_region m
    ON m.origen = b.Org AND m.destino = b.Dst

dimensions:
  - name: aerolinea
    expr: Carrier
    display_name: Airline
    comment: IATA code of the airline offering the fare. TS is Tailspin. Competitor = any code other than TS.
    synonyms: ['carrier', 'airline code', 'competitor', 'competidor', 'código de aerolínea']

  - name: nombre_aerolinea
    expr: nombre_aerolinea
    display_name: Airline name
    comment: Commercial name of the airline according to Faredata (e.g. Tailspin, LATAM, Copa Air, JetSmart). Use it to translate names into IATA codes.
    synonyms: ['name', 'airline by name', 'nombre', 'aerolínea por nombre']

  - name: mercado
    expr: CONCAT(Org, '-', Dst)
    display_name: Market
    comment: Origin-destination market with hyphen (BOG-MAD). The itinerary or path is not part of the market.
    synonyms: ['OD', 'origin-destination', 'OD market', 'origen-destino', 'mercado OD']

  - name: ruta
    expr: ruta
    display_name: Route code
    comment: Market without hyphen (BOGMAD). Key for cfg_rvn_umbrales_ruta.
    synonyms: ['OD code', 'código OD']

  - name: origen
    expr: Org
    display_name: Origin
    comment: Origin airport (IATA).
    synonyms: ['from', 'origin airport', 'desde', 'aeropuerto de origen']

  - name: destino
    expr: Dst
    display_name: Destination
    comment: Destination airport (IATA).
    synonyms: ['to', 'destination airport', 'hacia', 'aeropuerto de destino']

  - name: region_origen
    expr: region_origen
    display_name: Origin region
    comment: RM region of the origin airport (Sudamérica, Norteamérica, Centroamérica, México or Europa).
    synonyms: ['departure region', 'from the region', 'región de salida', 'desde la región']

  - name: region_destino
    expr: region_destino
    display_name: Destination region
    comment: RM region of the destination airport (Sudamérica, Norteamérica, Centroamérica, México or Europa).
    synonyms: ['arrival region', 'to the region', 'región de llegada', 'hacia la región']

  - name: gerencia
    expr: gerencia
    display_name: Management unit
    comment: RM management unit responsible for the market (CAM, DOMESTIC, EUR, NAM, NSAM or SSAM).
    synonyms: ['management unit', 'RM management', 'domestic', 'gerencia comercial', 'gerencia de RM', 'gerencia doméstica', 'nacional']

  - name: punto_venta
    expr: Pos
    display_name: Point of sale
    comment: >-
      Country where the fare is offered (ISO alpha-2). It is always the origin country of the market: BOG-MAD only has CO,
      MAD-MDE only has ES. There is no other point of sale for any route.
    synonyms: ['POS', 'point of sale', 'punto de venta']

  - name: fecha_vuelo
    expr: DepDate
    display_name: Flight date
    comment: Departure date of the quoted flight (DepDate).
    synonyms: ['DepDate', 'departure date', 'to fly on', 'para volar el', 'fecha de salida']

  - name: mes_vuelo
    expr: DATE_TRUNC('MONTH', DepDate)
    display_name: Flight month
    comment: First day of the month of the flight date.
    synonyms: ['departure month', 'mes de salida']

  - name: fecha_observacion
    expr: ObsDate
    display_name: Observation date
    comment: Date on which the fare was captured (snapshot, ObsDate).
    synonyms: ['snapshot', 'ObsDate', 'data date', 'capture date', 'record', 'fecha de captura', 'fecha de venta', 'registro']

  - name: dias_anticipacion
    expr: DATEDIFF(DepDate, ObsDate)
    display_name: Days in advance
    comment: Days between the observation date and the flight date.
    synonyms: ['anticipation', 'AP', 'advance purchase', 'anticipación']

  - name: tipo_mercado
    expr: tipo_mercado
    display_name: Market type
    comment: Doméstico (BOGMDE, BOGCTG, BAQBOG, BOGCLO, BOGSMR, BOGCUC and GYEUIO) or Internacional (the remaining 17 routes).
    synonyms: ['domestic', 'international', 'doméstico', 'internacional', 'nacional']

  - name: segmento_anticipacion
    display_name: Anticipation segment
    comment: >-
      Booking anticipation. International Corta (short) 0-30, Media (medium) 31-90, Larga (long) >90 days.
      Domestic Corta (short) 0-10, Media (medium) 11-30, Larga (long) >30 days.
    synonyms: ['short AP', 'short anticipation', 'medium AP', 'long AP', 'AP segment', 'AP corto', 'anticipación corta', 'AP medio', 'AP largo', 'segmento AP']
    # Limits of each segment in days: change them here and in the comment.
    expr: |
      CASE WHEN tipo_mercado = 'Doméstico' THEN
             CASE WHEN DATEDIFF(DepDate, ObsDate) <= 10 THEN 'Corta'
                  WHEN DATEDIFF(DepDate, ObsDate) <= 30 THEN 'Media'
                  ELSE 'Larga' END
           ELSE
             CASE WHEN DATEDIFF(DepDate, ObsDate) <= 30 THEN 'Corta'
                  WHEN DATEDIFF(DepDate, ObsDate) <= 90 THEN 'Media'
                  ELSE 'Larga' END
      END

  - name: tipo_viaje
    expr: tipo_viaje
    display_name: Trip type
    comment: OW (one way) when Price = PriceOut; RT (round trip) otherwise. Only fares of the same type are compared.
    synonyms: ['one way', 'round trip', 'return', 'OW', 'RT', 'solo ida', 'ida y vuelta', 'ida y regreso']

  - name: moneda
    expr: Currency
    display_name: Currency
    comment: Currency of the fare (USD or COP). Only fares in the same currency are compared.
    synonyms: ['currency', 'divisa']

measures:
  - name: tarifa_minima
    expr: MIN(tarifa_min)
    display_name: Minimum fare
    comment: Minimum available fare in the currency of the moneda column. Always group or filter by currency and trip type.
    synonyms: ['lowest fare', 'minimum price', 'fare', 'price', 'tarifa más baja', 'precio mínimo']

  - name: tarifa_minima_usd
    expr: MIN(tarifa_min_usd)
    display_name: Minimum fare (USD)
    comment: Minimum fare converted to USD by Faredata. Auxiliary; the official comparison uses tarifa_minima by currency.
    synonyms: ['fare in dollars', 'tarifa en dólares']

  - name: tarifa_minima_cop
    expr: MIN(tarifa_min_cop)
    display_name: Minimum fare (COP)
    comment: Minimum fare converted to COP by Faredata. Auxiliary.
    synonyms: ['fare in pesos', 'tarifa en pesos']

  - name: tarifa_minima_tailspin
    expr: MIN(tarifa_min_av)
    display_name: Tailspin minimum fare
    comment: >-
      Minimum fare of Tailspin (TS) in the same market, flight date, snapshot, trip type and currency.
      It also works when grouping by airline: on the row of each competitor it shows the TS fare it is compared with.
    synonyms: ['Tailspin fare', 'our fare', 'TS fare', 'tarifa de Tailspin', 'nuestra tarifa', 'tarifa TS']

  - name: tarifa_minima_competencia
    expr: MIN(tarifa_min) FILTER (WHERE Carrier <> 'TS')
    display_name: Competition minimum fare
    comment: >-
      Minimum fare of the airlines other than TS in the group. Without grouping by airline it is the minimum of the whole competition;
      grouping by airline it is the one of each competitor.
    synonyms: ['competition fare', 'competition minimum', 'competitor fare', 'tarifa de la competencia', 'mínima de la competencia', 'tarifa del competidor']

  - name: diferencia_competencia_pct
    expr: 100 * (MEASURE(tarifa_minima_tailspin) - MEASURE(tarifa_minima_competencia)) / NULLIF(MEASURE(tarifa_minima_competencia), 0)
    display_name: Difference against the competition (%)
    comment: >-
      (TS minimum fare − competition minimum fare) / competition minimum fare × 100.
      Positive = Tailspin above. Always group by market, flight date, snapshot, trip type and currency;
      add aerolinea to compare against a specific competitor.
    synonyms: ['difference against the competition', 'gap', 'diferencia frente a la competencia', 'brecha']

  - name: umbral_competitividad_pct
    expr: 100 * MAX(umbral_competitividad)
    display_name: Competitiveness threshold (%)
    comment: >-
      Competitiveness threshold of the route in percentage points (3 = 3 %): 3 % on international routes and 1 % on
      domestic ones. Beyond + this value the TS fare is Superior to the competition, beyond − this value
      it is Inferior and within ± this value there is Igualdad. Taken from cfg_rvn_umbrales_ruta. Valid only when grouping by
      route or market.
    synonyms: ['competitiveness threshold', 'parity threshold', 'tolerance', 'umbral de competitividad', 'umbral de igualdad', 'tolerancia']

  - name: posicion_competitiva
    expr: |
      CASE WHEN MEASURE(diferencia_competencia_pct) IS NULL THEN NULL
           WHEN MEASURE(umbral_competitividad_pct) IS NULL THEN 'Sin umbral definido'
           WHEN ROUND(MEASURE(diferencia_competencia_pct), 1) >  MEASURE(umbral_competitividad_pct) THEN 'Superior'
           WHEN ROUND(MEASURE(diferencia_competencia_pct), 1) < -MEASURE(umbral_competitividad_pct) THEN 'Inferior'
           ELSE 'Igualdad'
      END
    display_name: Competitive position
    comment: >-
      Position of the Tailspin minimum fare against the competition in three levels, based on the competitiveness
      threshold of the route: Superior (difference greater than +threshold, TS more expensive), Igualdad (within ±threshold) and
      Inferior (difference lower than −threshold, TS cheaper). The difference is rounded to 1 decimal before it is compared
      with the threshold. NULL if there is no TS fare and competition fare to
      compare. Always group by market, flight date, snapshot, trip type and currency: without market it compares
      fares of different markets and the result is wrong. To count positions over a period, compute it at that
      level and count in the query. TS cheaper = Inferior.
    synonyms: ['position', 'we are expensive', 'we are cheap', 'very cheap', 'uncompetitive', 'competitiveness', 'posición', 'estamos caros', 'estamos baratos', 'muy baratos', 'descompetitivos', 'competitividad', 'superior', 'inferior', 'igualdad']

  - name: umbral_proteccion_pct
    expr: 100 * MAX(umbral_proteccion)
    display_name: Protection threshold (%)
    comment: >-
      Percentage above the TS fare from which a competitor protects demand, in percentage points,
      taken from cfg_rvn_umbrales_ruta. Valid only when grouping by route or market.
    synonyms: ['demand protection threshold', 'umbral de protección de demanda']

  - name: diferencia_proteccion_pct
    expr: 100 * (MEASURE(tarifa_minima_competencia) - MEASURE(tarifa_minima_tailspin)) / NULLIF(MEASURE(tarifa_minima_tailspin), 0)
    display_name: Competitor premium over TS (%)
    comment: >-
      (competitor minimum fare − TS minimum fare) / TS minimum fare × 100. Positive = the competitor is more expensive.
      Group by aerolinea to get it by competitor.
    synonyms: ['competitor premium', 'protection difference', 'sobreprecio del competidor', 'diferencia de protección']

  - name: protege_demanda
    expr: |
      CASE WHEN MEASURE(diferencia_proteccion_pct) IS NULL OR MEASURE(umbral_proteccion_pct) IS NULL THEN NULL
           ELSE ROUND(MEASURE(diferencia_proteccion_pct), 1) > MEASURE(umbral_proteccion_pct)
      END
    display_name: Protects demand
    comment: >-
      True when the competitor exceeds the TS fare by more than the protection threshold of the route, with the
      difference rounded to 1 decimal. Apply only in
      short anticipation (segmento_anticipacion = 'Corta') and grouping by aerolinea, market, flight date, snapshot,
      trip type and currency. NULL if no protection threshold is defined.
    synonyms: ['demand protection', 'competitor protecting', 'protected periods', 'protección de demanda', 'competidor protegiendo', 'periodos protegidos']

  - name: tarifa_inicial
    expr: MIN_BY(tarifa_min, ObsDate)
    display_name: Initial fare
    comment: >-
      Minimum fare on the first snapshot of the filtered period. Group by aerolinea, mercado, fecha_vuelo,
      tipo_viaje and moneda (without fecha_observacion) and filter the range of snapshots to compare.
    synonyms: ['starting fare', 'initial price', 'tarifa al inicio', 'precio inicial']

  - name: tarifa_final
    expr: MAX_BY(tarifa_min, ObsDate)
    display_name: Final fare
    comment: >-
      Minimum fare on the last snapshot of the filtered period. Group by aerolinea, mercado, fecha_vuelo,
      tipo_viaje and moneda (without fecha_observacion) and filter the range of snapshots to compare.
    synonyms: ['ending fare', 'final price', 'current fare', 'tarifa al final', 'precio final', 'tarifa actual']

  - name: variacion_pct
    expr: 100 * (MEASURE(tarifa_final) - MEASURE(tarifa_inicial)) / NULLIF(MEASURE(tarifa_inicial), 0)
    display_name: Price variation (%)
    comment: >-
      (final fare − initial fare) / initial fare × 100 for the same flight date between the first and the last
      snapshot of the filtered period. Positive = the fare went up.
    synonyms: ['variation', 'price change', 'sell-up', 'how much it went up', 'how much it went down', 'variación', 'cambio de precio', 'cuánto subió', 'cuánto bajó']

  - name: direccion_variacion
    expr: |
      CASE WHEN MEASURE(variacion_pct) IS NULL THEN NULL
           WHEN MEASURE(variacion_pct) > 0 THEN 'Al alza'
           WHEN MEASURE(variacion_pct) < 0 THEN 'A la baja'
           ELSE 'Sin cambio'
      END
    display_name: Direction of the variation
    comment: Al alza (up), A la baja (down) or Sin cambio (no change) according to the sign of variacion_pct.
    synonyms: ['trend', 'went up or down', 'tendencia', 'subió o bajó']

  - name: promedio_tarifa_minima
    expr: CASE WHEN COUNT(DISTINCT Currency) = 1 THEN AVG(tarifa_min) END
    display_name: Average minimum fare
    comment: Average of the daily minimum fares of the group. NULL if the group has more than one currency. Always group by currency.
    synonyms: ['average', 'mean', 'promedio']

  - name: mediana_tarifa_minima
    expr: CASE WHEN COUNT(DISTINCT Currency) = 1 THEN PERCENTILE(tarifa_min, 0.5) END
    display_name: Median minimum fare
    comment: Median of the daily minimum fares of the group. NULL if the group has more than one currency. Always group by currency.
    synonyms: ['median', 'mediana']

  - name: fechas_con_tarifa
    expr: COUNT(DISTINCT DepDate)
    display_name: Flight dates with a fare
    comment: Number of distinct flight dates with a fare in the group.
    synonyms: ['evaluated dates', 'fechas evaluadas']

  - name: primer_snapshot
    expr: MIN(ObsDate)
    display_name: First snapshot
    comment: Earliest observation date of the group. Together with ultimo_snapshot it gives the period of a variation.
    synonyms: ['first capture', 'primera captura']

  - name: ultimo_snapshot
    expr: MAX(ObsDate)
    display_name: Latest snapshot
    comment: Latest observation date of the group. Always compute it by market (GROUP BY mercado), because on weekends only some routes are captured.
    synonyms: ['latest data date', 'most recent snapshot', 'último registro', 'snapshot más reciente']

  - name: ultimo_registro
    expr: MAX(concat(CAST(ObsDate AS STRING), ' ', substr(hora_observacion, 1, 5)))
    display_name: Latest record (date and time)
    comment: >-
      Latest observation date and time of the group, as text YYYY-MM-DD HH:MM (Faredata ObsDate and ObsTime,
      without time zone). Group by aerolinea and mercado to get the latest record of each airline in each market.
    synonyms: ['latest record', 'date and time', 'capture time', 'last update', 'latest data', 'registro más reciente', 'fecha y hora', 'hora de captura', 'última actualización', 'último dato']

  - name: tax_tarifa_minima
    expr: MIN_BY(tax_min, tarifa_min)
    display_name: Tax of the minimum fare
    comment: >-
      Taxes, surcharges and fees included in the minimum fare of the group, in the same currency. The minimum fare already
      includes them.
    synonyms: ['taxes', 'fees', 'surcharges', 'impuestos', 'tasas', 'cargos']

  - name: tarifa_base_minima
    expr: MEASURE(tarifa_minima) - MEASURE(tax_tarifa_minima)
    display_name: Base fare of the minimum fare
    comment: Minimum fare without taxes (minimum fare − tax of the minimum fare), in the same currency.
    synonyms: ['base fare', 'base price', 'fare without taxes', 'net fare', 'precio base', 'tarifa sin impuestos', 'tarifa neta']

  - name: tax_tailspin
    expr: MIN_BY(tax_min_av, tarifa_min_av)
    display_name: Tailspin tax
    comment: Tax included in the Tailspin minimum fare of the same point (see tarifa_minima_tailspin).
    synonyms: ['Tailspin taxes', 'our taxes', 'taxes de Tailspin', 'nuestros taxes']

  - name: tax_competencia
    expr: MIN_BY(tax_min, tarifa_min) FILTER (WHERE Carrier <> 'TS')
    display_name: Competition tax
    comment: Tax included in the competition minimum fare of the group (see tarifa_minima_competencia).
    synonyms: ['competition taxes', 'competitor taxes', 'taxes de la competencia', 'taxes del competidor']

  - name: tarifa_base_tailspin
    expr: MEASURE(tarifa_minima_tailspin) - MEASURE(tax_tailspin)
    display_name: Tailspin base fare
    comment: Tailspin minimum fare without taxes.
    synonyms: ['Tailspin base price', 'our base fare', 'precio base de Tailspin', 'nuestra tarifa base']

  - name: tarifa_base_competencia
    expr: MEASURE(tarifa_minima_competencia) - MEASURE(tax_competencia)
    display_name: Competition base fare
    comment: Competition minimum fare without taxes.
    synonyms: ['competition base price', 'precio base de la competencia']

  - name: diferencia_competencia
    expr: MEASURE(tarifa_minima_tailspin) - MEASURE(tarifa_minima_competencia)
    display_name: Difference against the competition
    comment: >-
      TS minimum fare − competition minimum fare, in the currency of the group. It is the exact sum of
      diferencia_tax and diferencia_tarifa_base. Positive = Tailspin above. Group as diferencia_competencia_pct.
    synonyms: ['price difference', 'absolute difference', 'diferencia en precio', 'diferencia absoluta']

  - name: diferencia_tax
    expr: MEASURE(tax_tailspin) - MEASURE(tax_competencia)
    display_name: Tax difference against the competition
    comment: TS tax − competition tax. Part of diferencia_competencia that is due to taxes.
    synonyms: ['difference due to taxes', 'tax difference', 'diferencia por taxes', 'diferencia de impuestos']

  - name: diferencia_tarifa_base
    expr: MEASURE(tarifa_base_tailspin) - MEASURE(tarifa_base_competencia)
    display_name: Base fare difference against the competition
    comment: TS base fare − competition base fare. Part of diferencia_competencia that is due to the base price.
    synonyms: ['difference due to base price', 'net fare difference', 'diferencia por precio base', 'diferencia de tarifa neta']

  - name: registros_fuente
    expr: SUM(registros)
    display_name: Source records
    comment: Number of Gold records summarized in the group (itineraries and fare families). For control only; hidden in the Genie space.
$$;
