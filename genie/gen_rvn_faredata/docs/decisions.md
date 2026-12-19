# Decisions

## Data

| Topic | Decision |
|---|---|
| Source | Gold `dya_fac_rvn_faredataprice`; a snapshot is an `ObsDate` (several captures per day) |
| Grain | `Carrier`, market, point of sale, flight date, observation date, trip type, currency. `Source` is out: TS, LA and CM have two |
| Trip type | `Price = PriceOut` is OW; otherwise RT. Matches 100 % with empty `Stay` |
| Currency | One per route: COP in the six domestic routes of Colombia, USD in the rest. Never compared or added |
| Latest data | By market: on weekends only 6 or 7 routes are captured |
| Deleted records | `IND_DEL` does not exist in Gold; pending confirmation with COM |
| Routes | `routes.csv`, one direction each |

## Business rules (Revenue Management, 2026-11-20)

| Rule | Value |
|---|---|
| Position | Superior, Igualdad, Inferior: above, within or below the competitiveness threshold |
| Competitiveness threshold | 3 % international, 1 % domestic |
| Demand protection | 30 %, short anticipation |
| «Cheaper» (*más barata*) | Inferior |
| «Best fare» (*mejor tarifa*) | Always the minimum fare |
| «Next month» (*próximo mes*) | Next 30 days; pending confirmation with RM |

## Design

| Topic | Decision and reason |
|---|---|
| Functions | Each business calculation is a certified function: Genie only chooses the parameters |
| Dates | Text YYYY-MM-DD: Genie does not support DATE parameters in certified functions |
| Optional parameters | Genie sends the text 'NULL'; `fn_rvn_valor` turns it into NULL |
| Materialized view | Under the metric view: its internal materialization is not used inside functions |
| Joins | In the source query of the metric view: in `joins`, measures that combine tables fail |
| Thresholds and regions | Live joins, so their changes do not wait for the refresh |
| Refresh | `TRIGGER ON UPDATE AT MOST EVERY INTERVAL 15 MINUTES`, without a job |
| Variables in SQL | Replaced in memory by `deploy_objects.py`: Databricks does not replace them in `.sql`, and the metric view YAML takes no SQL parameters |
| Bundles | Space and evaluation are deployed apart (`genie/gen_rvn_faredata`, `jobs/job_eval_gen_rvn_faredata`) and do not read each other's files: they meet in Databricks, through the space and the questions table |
| Objects | Created by `deploy_objects.py` as predeploy script of the space bundle, not by a job: one command deploys objects and space, in that order |
| Evaluation questions | Published by the deployment as a table, already rendered: the evaluation does not need routes, rendering nor the benchmarks file |
| Definition of the space | Complex variable of the bundle (YAML), where `${var.*}` are replaced. In a JSON file they are not |
| Scorers | Registered with the values replaced: MLflow runs them isolated, so warehouse and judge are written inside |
| Evaluation | The table is the verified answer: certified functions return no text |
