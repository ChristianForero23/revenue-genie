# Results

| Date | Change measured | Genie benchmarks | MLflow |
|---|---|---|---|
| 2026-11-17 | Queries written by Genie on the metric view | 11 to 14 of 32 | 51 % |
| 2026-11-19 | Certified functions | 30 of 32 | 97 % (37 of 38), grading the table |
| 2026-11-20 | Final thresholds, three positions | 32 of 32 | 92 % (34 of 37) |
| 2026-11-23 | Materialized view | 30 of 32 | not run |
| 2026-11-24 | Narrower questions and guardrails | 31 of 32 | 44 of 49 |
| 2026-11-24 | Guardrail fixes | 32 of 32 | 46 of 49 |
| 2026-11-24 | Currencies and next month | 31 of 32 | 47 and 46 of 49 |
| 2026-11-24 | Routes from the config table | 31 of 32 | 46 of 49 |
| 2026-11-26 | Evaluation job apart, dataset from the questions table | 32 of 32 | 48 of 49 |
| 2026-11-30 | Latest record (date and time) and tax / base fare split | 34 of 34 | 46 of 51 |

Not measured since: the change that stopped using the word «modelo» ("model") in the answers, and this restructuring.

- Metric view against Gold: 7 of 7. Functions against references: 23 of 23.
- Function time, warehouse running: 1.0 to 1.6 s (1.6 to 6.7 s before the materialized view).
- Automatic refresh observed once: Gold 22:47 UTC, view 22:51 UTC, full recompute (2026-11-23).

## Known issues

| Issue | Status |
|---|---|
| The BOG-MEX against Copa question returns every market | Systematic |
| Four example queries have a fixed market (`competitive_position`, `position_count`, `position_by_date`, `market_comparison`) | Pending |
| A protection reference covers 30 days and its question asks for 28 | Pending |
| Benchmarks and references use fixed dates of December 2026 | They expire |
| Currencies ordered in the text; reverse direction | Intermittent |
| Freshness alert | Not created |
| Reconciliation with Pharos (BOG-MAD, TS, flight 2026-06-11) | Pharos value pending |

## Gold observations for COM (snapshot 2026-11-05)

- 79 repeated `HashKey`, same grain and different price.
- 57 days without a snapshot before July 2025; 2026-11-06 was missing.
- Weekends with 6 or 7 routes: confirm that it is expected.

The full log, with the raw results, is in the tag `baseline-2026-11-25` (`tests/benchmarks/benchmarks.md`).
