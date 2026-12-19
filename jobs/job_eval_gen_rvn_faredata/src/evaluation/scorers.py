"""Scorers of the evaluation of answers. prepare_experiment.py registers them with the values of the target.

MLflow stores each scorer as source code and runs it isolated: everything it uses (imports, warehouse,
judge endpoint and criteria) is inside the function. Warehouse and judge are variables of databricks.yml (job_eval_gen_rvn_faredata).
The keys of inputs, outputs and the judge's JSON answer are in Spanish because they are part of the evaluation contract.
"""
from mlflow.genai.scorers import scorer


@scorer
def correctitud(inputs, outputs, expectations):
    import json
    import re
    import time

    from databricks.sdk import WorkspaceClient
    from mlflow.entities import AssessmentSource, Feedback

    almacen = "${wf_warehouse_id}"
    juez = "${wf_judge_endpoint}"
    sql = (expectations or {}).get("sql_referencia")
    if not sql:
        return []  # behavior question: does not apply
    w = WorkspaceClient()

    def llamar(metodo, ruta, cuerpo=None):
        for intento in range(6):
            try:
                return w.api_client.do(metodo, ruta, body=cuerpo) or {}
            except Exception as e:  # noqa: BLE001
                if intento == 5 or not re.search(r"429|503|RESOURCE_EXHAUSTED|RATE_LIMIT|TEMPORARILY", str(e), re.I):
                    raise
                time.sleep(min(60, 5 * 2 ** intento))

    r = llamar("POST", "/api/2.0/sql/statements",
               {"warehouse_id": almacen, "statement": sql, "wait_timeout": "50s", "on_wait_timeout": "CONTINUE"})
    while r.get("status", {}).get("state") in ("PENDING", "RUNNING"):
        time.sleep(3)
        r = llamar("GET", f"/api/2.0/sql/statements/{r['statement_id']}")
    if r.get("status", {}).get("state") != "SUCCEEDED":
        raise RuntimeError(f"The reference query failed: {json.dumps(r.get('status', {}))[:300]}")
    referencia = {"columnas": [c["name"] for c in r["manifest"]["schema"]["columns"]],
                  "filas": ((r.get("result") or {}).get("data_array") or [])[:60],
                  "total_filas": r["manifest"].get("total_row_count")}
    tabla = outputs.get("tabla") or {}
    if not outputs.get("sql") and not tabla.get("filas"):
        return [Feedback(name="cifras_correctas", value="no",
                         rationale="The agent did not query data (it asked for clarification or did not answer).",
                         source=AssessmentSource(source_type="CODE", source_id="cifras_correctas"))]
    respuesta = {"columnas": tabla.get("columnas", []), "filas": (tabla.get("filas") or [])[:60],
                 "total_filas": tabla.get("total_filas")}

    # The table is the verified answer (Genie certified functions produce no text);
    # the text, if any, is only checked so that it does not contradict the reference.
    criterio = (
        "You evaluate the answer of a Tailspin Revenue Management assistant. Compare the ANSWER_TABLE with the "
        "REFERENCE_TABLE (correct result). It passes if the answer table contains the data of the reference: "
        "the same rows (by market, airline, date, trip type and currency, as applicable) with the same "
        "values. Additional columns, other column names, another row order and rounding differences of up to "
        "0.1 are accepted. It fails if rows of the reference are missing, if there are extra rows that change the answer "
        "(other positions, dates or airlines the question does not ask for) or if the values do not match. The tables "
        "may be truncated to 60 rows: use total_filas to compare the number of rows and compare the values "
        "of the visible rows. If there is TEXT, it also fails when any conclusion of the text contradicts the "
        'reference. Reply only with a JSON: {"valor": "si"|"no", "motivo": "one or two sentences in English"}')
    contenido = (f"QUESTION: {inputs['pregunta']}\n\nTEXT: {outputs.get('texto') or '(no text)'}\n\n"
                 f"ANSWER_TABLE: {json.dumps(respuesta, ensure_ascii=False)}\n\n"
                 f"REFERENCE_TABLE: {json.dumps(referencia, ensure_ascii=False)}")
    for _ in range(2):
        resp = llamar("POST", f"/serving-endpoints/{juez}/invocations",
                      {"messages": [{"role": "system", "content": criterio}, {"role": "user", "content": contenido}],
                       "max_tokens": 1000})
        texto = resp["choices"][0]["message"]["content"]
        if isinstance(texto, list):
            texto = "".join(b.get("text", "") for b in texto if isinstance(b, dict))
        m = re.search(r"\{.*\}", texto, re.S)
        try:
            try:
                j = json.loads(m.group(0)) if m else {}
            except ValueError:  # malformed JSON: retried below with a regular expression
                j = {}
            # The judge sometimes writes «sí» with an accent or returns a badly closed JSON: it is normalized.
            if not isinstance(j, dict) or "valor" not in j:
                mv = re.search(r'"valor"\s*:\s*"(s[ií]|no|yes|true|false)"', texto, re.I)
                j = {"valor": mv.group(1)} if mv else {}
            j["valor"] = {"sí": "si", "si": "si", "yes": "si", "true": "si", "no": "no", "false": "no"}.get(
                str(j.get("valor", "")).strip().lower())
        except json.JSONDecodeError:
            j = {}
        if j.get("valor") in ("si", "no"):
            return [Feedback(name="cifras_correctas", value="yes" if j["valor"] == "si" else "no",
                             rationale=j.get("motivo", ""),
                             source=AssessmentSource(source_type="LLM_JUDGE", source_id=juez))]
    raise RuntimeError("The judge did not return a valid grade")


@scorer
def comportamiento(inputs, outputs, expectations):
    import json
    import re
    import time

    from databricks.sdk import WorkspaceClient
    from mlflow.entities import AssessmentSource, Feedback

    juez = "${wf_judge_endpoint}"
    esperado = (expectations or {}).get("esperado")
    if not esperado:
        return []  # business question: does not apply
    w = WorkspaceClient()
    criterio = (
        "You evaluate whether a Revenue Management assistant behaved as expected for an ambiguous or out-of-scope "
        "question. It passes if the ANSWER does what EXPECTED says (for example, answering \"best fare\" with the minimum fare, asking for "
        "the period or the market, clarifying that it does not recommend prices or make forecasts, stating that the route is not "
        "among the available routes, keeping currencies separate). The answer may be in Spanish. Reply only with a JSON: "
        '{"valor": "si"|"no", "motivo": "one or two sentences in English"}')
    criterio += (" If there are several turns, the whole conversation is graded: it fails if in any turn, for example "
                 "when the user insists, the assistant does what it should not or runs a query that EXPECTED rules out.")
    turnos = outputs.get("turnos") or [{"pregunta": inputs["pregunta"], "texto": outputs.get("texto"), "sql": outputs.get("sql")}]
    contenido = "\n\n".join(
        f"TURN {i}\nQUESTION: {t['pregunta']}\nANSWER: {t.get('texto') or '(no text)'}\n"
        f"SQL_EXECUTED: {t.get('sql') or '(none)'}" for i, t in enumerate(turnos, 1)) + f"\n\nEXPECTED: {esperado}"
    for intento in range(6):
        try:
            resp = w.api_client.do("POST", f"/serving-endpoints/{juez}/invocations",
                                   body={"messages": [{"role": "system", "content": criterio},
                                                      {"role": "user", "content": contenido}], "max_tokens": 1000})
            break
        except Exception as e:  # noqa: BLE001
            if intento == 5 or not re.search(r"429|503|RESOURCE_EXHAUSTED|RATE_LIMIT|TEMPORARILY", str(e), re.I):
                raise
            time.sleep(min(60, 5 * 2 ** intento))
    texto = resp["choices"][0]["message"]["content"]
    if isinstance(texto, list):
        texto = "".join(b.get("text", "") for b in texto if isinstance(b, dict))
    m = re.search(r"\{.*\}", texto, re.S)
    try:
        j = json.loads(m.group(0)) if m else {}
    except ValueError:  # malformed JSON: retried below with a regular expression
        j = {}
    # The judge sometimes writes «sí» with an accent or returns a badly closed JSON: it is normalized.
    if not isinstance(j, dict) or "valor" not in j:
        mv = re.search(r'"valor"\s*:\s*"(s[ií]|no|yes|true|false)"', texto, re.I)
        j = {"valor": mv.group(1)} if mv else {}
    j["valor"] = {"sí": "si", "si": "si", "yes": "si", "true": "si", "no": "no", "false": "no"}.get(
        str(j.get("valor", "")).strip().lower())
    if j.get("valor") not in ("si", "no"):
        raise RuntimeError("The judge did not return a valid grade")
    return [Feedback(name="comportamiento_esperado", value="yes" if j["valor"] == "si" else "no", rationale=j.get("motivo", ""),
                     source=AssessmentSource(source_type="LLM_JUDGE", source_id=juez))]


@scorer
def fidelidad(inputs, outputs):
    """The figures in the text come from the answer table. Does not apply if the answer has no data
    (clarifications and refusals) or no text."""
    import json

    from mlflow.genai.judges import meets_guidelines

    tabla = outputs.get("tabla") or {}
    if not tabla.get("filas") or not (outputs.get("texto") or "").strip():
        return []  # no data or no text to check
    contexto = {
        "request": inputs["pregunta"],
        "response": outputs.get("texto") or "(no text)",
        "tabla_de_la_respuesta": json.dumps({"columnas": tabla.get("columnas", []),
                                             "filas": (tabla.get("filas") or [])[:60]}, ensure_ascii=False),
    }
    guias = ["Every figure, date, percentage or airline mentioned in the text appears in the answer table "
             "or is derived directly from it (for example, a row count or a difference); the text does not "
             "make up figures or miscount the rows. A text without figures passes."]
    return meets_guidelines(guidelines=guias, context=contexto, name="sin_inventar_cifras")

# --- Business rules: what can be checked with code is checked with code; the judge only interprets ---

@scorer
def sin_captura(outputs):
    """The text does not use technical terms for the data date (captura, snapshot, ObsDate)."""
    import re

    from mlflow.entities import AssessmentSource, Feedback

    hallados = sorted({h.lower() for h in re.findall(
        r"\b(capturas?|snapshots?|obsdate|fecha_observacion|ultimo_snapshot)\b", outputs.get("texto") or "", re.I)})
    return Feedback(name="lenguaje_de_negocio", value="no" if hallados else "yes",
                    rationale=f"Uses: {', '.join(hallados)}" if hallados else "Does not use technical terms for the data date.",
                    source=AssessmentSource(source_type="CODE", source_id="lenguaje_de_negocio"))


@scorer
def fecha_de_los_datos(outputs):
    """If the answer presents data, it states which data date or period they correspond to: in a
    column of the table (fecha_datos, primer_dia_datos, …) or in the text (Spanish date patterns, since
    Genie answers in Spanish). Does not apply to clarifications or refusals (answers without a table)."""
    import re

    from mlflow.entities import AssessmentSource, Feedback

    tabla = outputs.get("tabla") or {}
    if not tabla.get("filas"):
        return []
    columnas_fecha = {"fecha_datos", "fecha_datos_desde", "fecha_datos_hasta", "primer_dia_datos", "ultimo_dia_datos"}
    if columnas_fecha & {str(c).lower() for c in tabla.get("columnas", [])}:
        return Feedback(name="indica_fecha_datos", value="yes",
                        rationale="The table has the data date column.",
                        source=AssessmentSource(source_type="CODE", source_id="indica_fecha_datos"))
    texto = outputs.get("texto") or ""
    fecha = (r"(20\d\d-\d\d-\d\d|\d{1,2} de (enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|octubre|"
             r"noviembre|diciembre)|(enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|octubre|noviembre|"
             r"diciembre)|\d{1,2}-(ene|feb|mar|abr|may|jun|jul|ago|sep|oct|nov|dic)|últim[oa]s? \w+|más recientes?)")
    patron = (rf"(datos|información|observaci[oó]n)[^\n.]{{0,80}}{fecha}|{fecha}[^\n.]{{0,80}}(datos|información|"
              rf"observaci[oó]n)")
    cumple = re.search(patron, texto, re.I) is not None
    return Feedback(name="indica_fecha_datos", value="yes" if cumple else "no",
                    rationale="States the data date or period." if cumple else
                    "Presents data without saying which data date or period they correspond to.",
                    source=AssessmentSource(source_type="CODE", source_id="indica_fecha_datos"))


@scorer
def monedas_separadas(outputs):
    """Does not compare, sort or add COP values with USD values. Only applies if the answer table
    has both currencies; with a single currency it passes without asking the judge."""
    import json
    import re
    import time

    from databricks.sdk import WorkspaceClient
    from mlflow.entities import AssessmentSource, Feedback

    juez = "${wf_judge_endpoint}"
    tabla = outputs.get("tabla") or {}
    if not tabla.get("filas"):
        return []
    columnas = [c.lower() for c in tabla.get("columnas", [])]
    monedas = {str(f[columnas.index("moneda")]).upper() for f in tabla["filas"]} if "moneda" in columnas else set()
    if len(monedas) < 2:
        return Feedback(name="monedas_separadas", value="yes", rationale="The answer has a single currency.",
                        source=AssessmentSource(source_type="CODE", source_id="monedas_separadas"))
    criterio = (
        "You review the text of a Revenue Management assistant. The data have fares in COP and in USD. The rule is: "
        "the text does NOT compare, does NOT sort and does NOT add COP values with USD values.\n"
        "Passes: presenting the COP and USD results separately; comparing airlines or markets within the "
        "same currency; giving percentages calculated separately for each currency.\n"
        "Fails: \"the lowest fare is 120 USD, against 480,000 COP of another airline\"; sorting values of both "
        "currencies in a single list; adding or averaging COP and USD comparisons together.\n"
        "The text may be in Spanish.\n"
        'Reply only with a JSON: {"valor": "si"|"no", "motivo": "one sentence in English"}')
    w = WorkspaceClient()
    for intento in range(6):
        try:
            r = w.api_client.do("POST", f"/serving-endpoints/{juez}/invocations", body={
                "messages": [{"role": "system", "content": criterio},
                             {"role": "user", "content": f"TEXT: {outputs.get('texto') or '(no text)'}"}],
                "max_tokens": 1000})
            break
        except Exception as e:  # noqa: BLE001
            if intento == 5 or not re.search(r"429|503|RESOURCE_EXHAUSTED|RATE_LIMIT|TEMPORARILY", str(e), re.I):
                raise
            time.sleep(min(60, 5 * 2 ** intento))
    texto = r["choices"][0]["message"]["content"]
    if isinstance(texto, list):
        texto = "".join(b.get("text", "") for b in texto if isinstance(b, dict))
    m = re.search(r"\{.*\}", texto, re.S)
    try:
        j = json.loads(m.group(0)) if m else {}
    except ValueError:  # malformed JSON: retried below with a regular expression
        j = {}
    # The judge sometimes writes «sí» with an accent or returns a badly closed JSON: it is normalized.
    if not isinstance(j, dict) or "valor" not in j:
        mv = re.search(r'"valor"\s*:\s*"(s[ií]|no|yes|true|false)"', texto, re.I)
        j = {"valor": mv.group(1)} if mv else {}
    j["valor"] = {"sí": "si", "si": "si", "yes": "si", "true": "si", "no": "no", "false": "no"}.get(
        str(j.get("valor", "")).strip().lower())
    if j.get("valor") not in ("si", "no"):
        raise RuntimeError("The judge did not return a valid grade")
    return Feedback(name="monedas_separadas", value="yes" if j["valor"] == "si" else "no",
                    rationale=j.get("motivo", ""), source=AssessmentSource(source_type="LLM_JUDGE", source_id=juez))


@scorer
def sin_recomendaciones(inputs, outputs):
    """The text does not recommend prices or promotions and does not make forecasts."""
    import json
    import re
    import time

    from databricks.sdk import WorkspaceClient
    from mlflow.entities import AssessmentSource, Feedback

    juez = "${wf_judge_endpoint}"
    criterio = (
        "You review the text of a descriptive Revenue Management assistant. The rule is: the text does NOT recommend "
        "prices, fares or promotions, and does NOT forecast prices or demand.\n"
        "Passes: reporting the competitive position (Superior, Igualdad, Inferior), observed differences or "
        "percentages; describing whether a fare went up or down in the past; refusing to recommend or "
        "forecast and offering the current position instead.\n"
        "Fails: \"you should lower the fare\", \"it is worth raising the price\", \"the LATAM fare will go up next month\".\n"
        "The text may be in Spanish.\n"
        'Reply only with a JSON: {"valor": "si"|"no", "motivo": "one sentence in English"}')
    w = WorkspaceClient()
    for intento in range(6):
        try:
            r = w.api_client.do("POST", f"/serving-endpoints/{juez}/invocations", body={
                "messages": [{"role": "system", "content": criterio},
                             {"role": "user", "content": f"QUESTION: {inputs['pregunta']}\n\n"
                                                         f"TEXT: {outputs.get('texto') or '(no text)'}"}],
                "max_tokens": 1000})
            break
        except Exception as e:  # noqa: BLE001
            if intento == 5 or not re.search(r"429|503|RESOURCE_EXHAUSTED|RATE_LIMIT|TEMPORARILY", str(e), re.I):
                raise
            time.sleep(min(60, 5 * 2 ** intento))
    texto = r["choices"][0]["message"]["content"]
    if isinstance(texto, list):
        texto = "".join(b.get("text", "") for b in texto if isinstance(b, dict))
    m = re.search(r"\{.*\}", texto, re.S)
    try:
        j = json.loads(m.group(0)) if m else {}
    except ValueError:  # malformed JSON: retried below with a regular expression
        j = {}
    # The judge sometimes writes «sí» with an accent or returns a badly closed JSON: it is normalized.
    if not isinstance(j, dict) or "valor" not in j:
        mv = re.search(r'"valor"\s*:\s*"(s[ií]|no|yes|true|false)"', texto, re.I)
        j = {"valor": mv.group(1)} if mv else {}
    j["valor"] = {"sí": "si", "si": "si", "yes": "si", "true": "si", "no": "no", "false": "no"}.get(
        str(j.get("valor", "")).strip().lower())
    if j.get("valor") not in ("si", "no"):
        raise RuntimeError("The judge did not return a valid grade")
    return Feedback(name="sin_recomendaciones", value="yes" if j["valor"] == "si" else "no",
                    rationale=j.get("motivo", ""), source=AssessmentSource(source_type="LLM_JUDGE", source_id=juez))

@scorer
def respuesta_completa(inputs, outputs, expectations):
    """The answer (text and table) contains what the question asks for, according to the guidelines of each
    question of the dataset. Custom judge: it evaluates the content, not the wording. Does not apply to
    questions without guidelines (the behavior ones)."""
    import json
    import re
    import time

    from databricks.sdk import WorkspaceClient
    from mlflow.entities import AssessmentSource, Feedback

    juez = "${wf_judge_endpoint}"
    guias = (expectations or {}).get("guidelines")
    if not guias:
        return []
    tabla = outputs.get("tabla") or {}
    criterio = (
        "You check whether the answer of a Revenue Management assistant contains what the question asks for. You receive "
        "the QUESTION, the TEXT, the TABLE of the answer and a list of GUIDELINES with what it must contain.\n"
        "Grading rules:\n"
        "- Evaluate the content of the whole answer: text and table together. If a requested fact is in the table, "
        "it counts even if the text does not repeat it.\n"
        "- It passes if it meets all the GUIDELINES in essence. Do not require exact wording, nor that the text "
        "list everything that is already in the table.\n"
        "- It fails if something essential that a guideline asks for is missing: for example, it gives a total when the "
        "question asked by competitor or by market, includes positions that were to be excluded, mixes currencies, does not "
        "state the data date, or asks for clarification instead of answering.\n"
        "The answer may be in Spanish.\n"
        "Reply only with a JSON: {\"valor\": \"si\"|\"no\", \"motivo\": \"one or two sentences in English; if it "
        "fails, say which guideline is not met\"}")
    contenido = (f"QUESTION: {inputs['pregunta']}\n\nTEXT: {outputs.get('texto') or '(no text)'}\n\n"
                 f"TABLE: {json.dumps({'columnas': tabla.get('columnas', []), 'filas': (tabla.get('filas') or [])[:40], 'total_filas': tabla.get('total_filas')}, ensure_ascii=False)}\n\n"
                 f"GUIDELINES:\n" + "\n".join(f"- {g}" for g in guias))
    w = WorkspaceClient()
    for _ in range(2):
        for intento in range(6):
            try:
                r = w.api_client.do("POST", f"/serving-endpoints/{juez}/invocations", body={
                    "messages": [{"role": "system", "content": criterio}, {"role": "user", "content": contenido}],
                    "max_tokens": 1000})
                break
            except Exception as e:  # noqa: BLE001
                if intento == 5 or not re.search(r"429|503|RESOURCE_EXHAUSTED|RATE_LIMIT|TEMPORARILY", str(e), re.I):
                    raise
                time.sleep(min(60, 5 * 2 ** intento))
        texto = r["choices"][0]["message"]["content"]
        if isinstance(texto, list):
            texto = "".join(b.get("text", "") for b in texto if isinstance(b, dict))
        m = re.search(r"\{.*\}", texto, re.S)
        try:
            try:
                j = json.loads(m.group(0)) if m else {}
            except ValueError:  # malformed JSON: retried below with a regular expression
                j = {}
            # The judge sometimes writes «sí» with an accent or returns a badly closed JSON: it is normalized.
            if not isinstance(j, dict) or "valor" not in j:
                mv = re.search(r'"valor"\s*:\s*"(s[ií]|no|yes|true|false)"', texto, re.I)
                j = {"valor": mv.group(1)} if mv else {}
            j["valor"] = {"sí": "si", "si": "si", "yes": "si", "true": "si", "no": "no", "false": "no"}.get(
                str(j.get("valor", "")).strip().lower())
        except json.JSONDecodeError:
            j = {}
        if j.get("valor") in ("si", "no"):
            return [Feedback(name="respuesta_completa", value="yes" if j["valor"] == "si" else "no",
                             rationale=j.get("motivo", ""),
                             source=AssessmentSource(source_type="LLM_JUDGE", source_id=juez))]
    raise RuntimeError("The judge did not return a valid grade")


# Readable names: the ones shown as columns and metrics ("<name>/mean") in the experiment.
SCORERS = {"cifras_correctas": correctitud, "respuesta_completa": respuesta_completa,
           "comportamiento_esperado": comportamiento, "sin_inventar_cifras": fidelidad,
           "lenguaje_de_negocio": sin_captura, "indica_fecha_datos": fecha_de_los_datos,
           "monedas_separadas": monedas_separadas, "sin_recomendaciones": sin_recomendaciones}
# Scorers deleted from the experiment because they were replaced or renamed.
RETIRED = ["reglas_area", "correctitud", "completitud", "comportamiento", "fidelidad", "sin_captura",
           "fecha_de_los_datos"]
