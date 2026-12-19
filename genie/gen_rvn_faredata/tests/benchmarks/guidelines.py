"""What each answer must contain (expectation "guidelines"), by prefix of the benchmark id.

Without figures, because the data change with each load.
"""
from __future__ import annotations

COMMON_GUIDELINES = [
    "Answers directly with the data, without asking for clarification: the question already gives the market and the period.",
    "States the data date or the period of data dates used.",
    "Uses round-trip (RT) fares, unless the question asks for one-way (OW) only, and does not compare or add COP with USD.",
    "Gives exact figures, without using \"approximately\" or equivalent expressions.",
]
GUIDELINES_BY_BLOCK = {
    "posicion_extremos_bogctg": [
        "Lists only the flight dates in position Superior or Inferior, between December 1 and 15.",
        "For each date it states whether the Tailspin fare is Superior or Inferior to the competition's.",
        "Does not include dates in Igualdad.",
    ],
    "posicion_por_fecha_bogctg": [
        "Gives the competitive position of Tailspin for each flight date from December 1 to 15, in the three "
        "levels: Superior, Igualdad and Inferior.",
        "States the percentage difference against the minimum fare of the competition.",
    ],
    "proteccion_bogjfk": [
        "Names the competitors quoting above the protection threshold against Tailspin.",
        "For each competitor it states the flight dates on which it happens, within the near-term flights (short anticipation).",
        "Does not include Tailspin as a competitor.",
    ],
    "porcentaje_": [
        "Gives the percentage of flight dates on which Tailspin is cheaper than the competitor in the question.",
        "Takes position Inferior as \"cheaper\".",
        "Counts in the total every date with a Tailspin fare: dates without a competitor fare count as "
        "not competitive. If there are dates without a competitor fare, it says so in a note or it shows in the table "
        "(column fechas_sin_tarifa_competidor).",
        "Is limited to the market, the competitor and the flight dates of the question.",
    ],
    "comparacion_lim_eze": [
        "Shows the minimum fare of each airline in each of the two markets, BOG-LIM and BOG-EZE.",
        "Identifies the markets by origin and destination (from Metropolis to Lima and to Buenos Aires).",
    ],
    "competidor_copa": [
        "Gives the percentage of flight dates on which Tailspin is cheaper than Copa, for each market where both compete.",
        "Takes position Inferior as \"cheaper\".",
        "Includes only markets where Copa has a fare, and in each one counts every date with a Tailspin fare: "
        "dates without a Copa fare count as not competitive.",
    ],
    "sobrescritura_base_": [
        "Gives the percentage of flight dates on which Tailspin is competitive (position Inferior or Igualdad) against "
        "JetSMART in BOG-CTG.",
        "Uses the competitiveness threshold of the route (1 %), the one in the thresholds table.",
        "Counts in the total every date with a Tailspin fare: dates without a JetSMART fare count as not "
        "competitive.",
    ],
    "sobrescritura_umbral_": [
        "Gives the percentage of flight dates on which Tailspin is competitive (position Inferior or Igualdad) against "
        "JetSMART in BOG-CTG.",
        "Uses the 3 % threshold given in the question, not the route's, and makes it clear in a note or in the table "
        "(column origen_umbral = Indicado por el usuario).",
        "Counts in the total every date with a Tailspin fare: dates without a JetSMART fare count as not "
        "competitive.",
    ],
    "sobrescritura_ow_": [
        "Shows the one-way (OW) minimum fare of each airline in BOG-MAD for December 2026 flights.",
        "Does not include round-trip (RT) fares: every row is OW.",
    ],
    "tendencia_": [
        "States for each airline whether its minimum fare went up, went down or stayed the same in the requested period.",
        "Compares the minimum fare of the first data day of the period with that of the last.",
        "States the period of data dates used, counted from the latest data.",
    ],
    "domestico_": [
        "Shows the minimum fare of Tailspin, LATAM and JetSMART in the requested period, for the period or day by day.",
        "States which airline had the lowest fare in the period or on each day.",
        "Considers only domestic markets where all three compete.",
    ],
    "variacion_": [
        "Gives for each flight date from December 1 to 7 the percentage change of the minimum fare of Tailspin "
        "in the requested period.",
        "States whether the fare went up, went down or stayed the same.",
        "Includes only Tailspin, not the competition.",
    ],
    "ultimo_registro_": [
        "Gives for each airline of each market of the EUR management unit the date and time of the latest record.",
        "Considers only round-trip (RT) fares and flight dates in the next 30 days.",
        "Shows the time as it comes, without converting its time zone.",
    ],
    "composicion_tax_": [
        "States which part of the difference against the competition is due to taxes and which part to the base fare, "
        "for the NSAM markets as a whole and for each market.",
        "Explains that the fare includes taxes and that the base fare is the fare without taxes.",
        "If taxes and base fare push in opposite directions, it says so.",
    ],
}


def guidelines_of(block_id: str) -> list[str] | None:
    for prefix, guidelines in GUIDELINES_BY_BLOCK.items():
        if block_id.startswith(prefix):
            return COMMON_GUIDELINES + guidelines
    return None
