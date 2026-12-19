# Revenue Management Genie: Conversational Fare Analytics on Databricks

A **Databricks AI/BI Genie space** that lets revenue management analysts at an airline (the fictional *Tailspin*, carrier code `TS`) ask questions in natural language about **minimum fares against the competition**. Typical questions:

- Where are we cheaper or more expensive?
- How did prices change in the last week of observation?
- Which competitor undercuts us on a given market?

The fares come from a third-party fare-shopping feed (the fictional *FareData*).

The project treats the Genie space as a **software product**. Its semantic layer is versioned, its business logic is certified as SQL functions, it is deployed with Databricks Asset Bundles, and every release is gated by an automated **evaluation job** that scores Genie's answers with MLflow.

> **Note:** this is an anonymized portfolio version of a real project. Company, vendor and resource names were replaced with fictitious values.

---

## Highlights

- **Semantic layer in Unity Catalog:**
  - A gold source feeds a materialized view, then a **metric view** with measures, dimensions, comments and synonyms.
  - On top of it sit **certified SQL functions** (`fn_rvn_*`) that encode the business calculations Genie must reuse instead of improvising.
- **Configuration as data.** Routes, competitiveness thresholds and region mappings live in `cfg_rvn_*` tables generated from versioned CSVs. Changing a threshold doesn't require a code change.
- **Space as code.** Instructions, example queries and benchmark questions are source files. `build_geniespace.py` compiles them into the deployable `*.geniespace.yml`, and a `--check` mode fails CI if the generated file is out of date.
- **Evaluation-driven releases.** A separate bundle deploys a job that:
  1. Runs Genie benchmarks.
  2. Grades the answers with MLflow: LLM judges plus deterministic scorers for the SQL result, data-freshness notes and no-capture handling.
  3. **Fails if the scores drop below the thresholds.**
- **Fully parameterized.** Catalog, schema, warehouse, groups and space ID are bundle variables for each target (`dev`, `qa`, `prd`). The SQL contains no hard-coded environment values.
- **Tested.** Local unit tests cover rendering, settings, the space build and the scorers, and SQL data-validation suites run against the gold layer.

---

## Architecture

```mermaid
flowchart LR
    subgraph UC["Unity Catalog"]
        GOLD[(Gold fares table)]
        CFG[(cfg_rvn_*<br/>routes · thresholds · regions)]
        MV[dya_fac_rvn_faredata_mv<br/>materialized view]
        MET[dya_fac_rvn_faredata_metric_vw<br/>metric view]
        FN[fn_rvn_*<br/>certified functions]
        Q[(eval questions table)]
    end

    subgraph Genie["AI/BI Genie space"]
        INS[instructions.md]
        EX[example SQL queries]
        BM[benchmarks]
    end

    subgraph Eval["Evaluation job (MLflow)"]
        RUN[run_benchmarks]
        SC[scorers<br/>LLM judges + deterministic]
        GATE{scores ≥ thresholds?}
    end

    GOLD --> MV --> MET --> FN
    CFG --> MV
    CFG --> FN
    MET & FN --> Genie
    U((Analyst)) <--> Genie
    Q --> RUN --> Genie
    RUN --> SC --> GATE
```

---

## Components

| Path | What it contains |
|---|---|
| [`genie/gen_rvn_faredata`](./genie/gen_rvn_faredata) | Bundle for the Genie space and the Unity Catalog objects it queries |
| `…/src/sql/` | Config tables, materialized view, metric view, certified functions, grants (one file per object) |
| `…/src/genie/` | Space sources: instructions, example queries, base space definition |
| `…/src/scripts/` | Object deployment (the bundle's `predeploy`), questions-table publishing, space build |
| `…/tests/` | `unit` (local), `data_validation` (SQL against gold), `benchmarks` (questions, references, guidelines) |
| `…/docs/` | [Deployment](./genie/gen_rvn_faredata/docs/deployment.md), [design decisions](./genie/gen_rvn_faredata/docs/decisions.md), [results](./genie/gen_rvn_faredata/docs/results.md) |
| [`jobs/job_eval_gen_rvn_faredata`](./jobs/job_eval_gen_rvn_faredata) | Bundle for the evaluation job: benchmark runner, scorers, experiment setup, manual notebook |

### Use cases covered

The space includes example queries for each use case:

- Competitive position by route and date.
- Demand protection (dates where only Tailspin offers a fare).
- Share of dates where Tailspin is competitive.
- Comparisons across markets.
- Head-to-head against a competitor.
- Regional and domestic trends.
- Relative price changes over an observation window.

---

## Tech stack

Databricks AI/BI Genie, Unity Catalog (metric views, materialized views, SQL functions and grants), Databricks SQL, Databricks Asset Bundles, MLflow (GenAI evaluation and LLM judges), Python, SQL and pytest.

---

## Getting started

```powershell
# Genie space + Unity Catalog objects
cd genie/gen_rvn_faredata
python -m venv .venv
.venv\Scripts\python -m pip install -r requirements-dev.txt
.venv\Scripts\python -m pytest tests/unit
databricks bundle validate -t dev
databricks bundle deploy  -t dev     # predeploy creates tables, views, functions, grants, questions table

# Evaluation job
cd ../../jobs/job_eval_gen_rvn_faredata
databricks bundle deploy -t dev
```

The values shared by both bundles (space ID, warehouse and questions table) must match in each `databricks.yml`.

### How to change things

| Change | Where | Then |
|---|---|---|
| Add a route or change a threshold | `src/sql/config/routes.csv` | `build_geniespace.py`, deploy |
| A business calculation | `src/sql/functions/` | deploy |
| How Genie behaves or words its answers | `src/genie/instructions.md`, example queries | `build_geniespace.py`, deploy |
| Evaluation questions | `tests/benchmarks/` | `build_geniespace.py`, deploy, update questions |
| Grading criteria | `jobs/…/src/evaluation/scorers.py` | update scorers |

---

## Notes

- Analysts use the space in Spanish, so Genie is instructed to answer in Spanish, and some scorers check Spanish phrases in the answers. Data values (positions, regions, periods) are Spanish literals from the source tables.
- Status: the `dev` configuration passes bundle validation and the unit tests of both bundles.
