# Transformation Roadmap 2026–2029 · v3 · digital maturity

**Investment builds enablers. Enablers and each process's digital maturity target make milestones possible. Milestones move metrics up their impact curve. Metrics create value.**

v3 (branch `claude/roadmap-v3-maturity`) builds on v2 (`claude/roadmap-v2`): every process has a current and a target digital maturity, from **M1 Manual** to **M5 Adaptive**. Changing a target changes which milestones are pursued, which enablers must be built, and how much of each metric's impact is reached.

```
                 PROCESSES (current → target M)
                          │
INVESTMENT → ENABLERS ────┴──► MILESTONES ──► METRICS ──impact curve──► VALUE
             (level M,          (level M,     (baseline → target at M5,
              in concepts)       due date)     % of impact vs M)
```

| Level | Name | Key trait |
|---|---|---|
| M1 | Manual | Dependence on human intervention |
| M2 | Assisted | Digital support to execution |
| M3 | Integrated | End-to-end integration and traceability |
| M4 | Automated | Automation and data-driven decisions |
| M5 | Adaptive | Anticipation, adaptability and continuous optimisation |

## Views

| View | What it answers |
|---|---|
| **Scenario › Cashflow** | What if: the **maturity target of each process** (M1–M5; levels below today are greyed out), adoption time, oil price, cost multiplier, **yearly budget cap**, acceleration, realisation. Headline KPIs against the base case: NPV, **NPV / investment** and **discounted payback**, each with its P90 (low case) and P10 (high case). The cumulative net value chart shows the P90 and P10 cumulative lines in red (toggle **P90 / P10** to hide them). By process, the change in milestones, value, cost and NPV; which enablers come in or drop out. The other views follow this scenario. Under the chart, **export detail** downloads an audit workbook (see below). |
| **Scenario › Frontier** | Which combination of targets is worth pursuing. Every combination is evaluated (each process from its current level to M5), or a representative sample when there are too many, and plotted against investment, with **NPV or ROI** on the vertical axis, plus NPV against its uncertainty. Pick a portfolio and apply it to the Cashflow sub-tab. |
| **Scenario › Acceleration** | How NPV changes if the whole programme is pulled forward, quarter by quarter, at the scenario's cost of acceleration (and within the budget cap, when on). |
| **Roadmap** | What, when, for what value, for the scenario's targets. Sub-views: Chronogram (per process, its maturity over time and milestones, above the enablers by group › concept), Value chain (Foundations → Enablers → Milestones → Metrics → Processes), Delivery, Value, and **Resources** (cash and people each year, with peaks, a year-by-year table and FTE-years by concept). |
| **Method** | How it works: the logic diagram, the M1–M5 levels and how to assess a process, the impact curves, definitions, and the data workbook (download, template). |

## Calculation

- **Scope**: a milestone is pursued when its process's target is at or above the milestone's level. Unticked processes in the Roadmap scope stay at their current level.
- **Investment**: the enablers that the pursued milestones require, with their foundations. `per_process` enablers scale with the processes that need them: (needing / served) ^ scalability.
- **Process exponent** (optional enabler column `process_exponent`, p): the enabler's input cost is the cost for the processes that need it at the base targets; a scenario where n processes need it pays (n / base)^p. 0 fixed, 1 proportional (an adoption plan sized for 3 processes costs 10/3 as much for 10), above 1 each extra process costs more, below 1 an upfront investment that gets cheaper per process. When set it replaces the cost_basis rule; empty keeps it. The base case is unchanged by construction.
- **Enabler level**: the maturity an enabler enables. It is checked, not used to add cost: an enabler of a higher level than a milestone that requires it is flagged in the Method view (level checks).
- **Ready date**: a milestone is ready when its last enabler or foundation goes live; late when after the end of its due month. A process reaches level L when its milestones up to L are ready (a level with no milestone of its own is reached with the next one up).
- **Metric value**: a metric climbs its impact curve through the levels of the milestones linked to it. Each step adds (curve(L) − curve(previous)) / (curve(M5) − curve(current)) of `value_musd`, ramped linearly over the adoption time from the date the step is reached, × realisation × driver (oil price or FTE cost vs base). `value_musd` is the annual value of going from the current level to M5.
- **Impact curves** (sheet `curve`, % of impact at M1…M5; editable): *Diminishing returns* 0-45-75-92-100 (production), *Threshold* 0-5-15-55-100 (man-hours), *Linear*, *S-curve* 0-10-45-85-100 (cycle times, NPT).
- **Cost / year**: capex over the build, concept people during the build, opex from go-live; all × cost multiplier. People: internal team × FTE cost; part-time SMEs × FTE cost × `sme_cost_factor` (config, optional, default 1 = fully charged; 0 = absorbed by the business); partners × FTE cost × (1 + partner premium).
- **Delivery** (Roadmap tab, beside Value chain): enablers going live and milestones achieved per year (late ones outlined), processes by maturity level at the end of each year (from the start level through history and the scenario targets), and the same by year in a table. Follows the scope and search; years before today are greyed.
- **Value** (Roadmap tab, beside Delivery): value generated to the horizon by kind of metric (metric column `metric_group`, else the metric name), summed across processes: ranked bars with the run rate at the horizon, value per year stacked for the five largest kinds, and a table (value, discounted value, share) that opens on each kind's metrics. Follows the Roadmap scope.
- **Uncertainty**: each metric carries a range, `value_low` / `value_high` (the low case P90 and the high case P10 of its value, industry exceedance convention, as a share of the estimate, which is the P50). The range sits on the metric, not the process: a process mixes kinds of value (barrels, hours, days of cycle) that are uncertain for different reasons, so one range per process would spread production and people alike. Metrics of the same kind (`metric_group`) are fully correlated; kinds are correlated by config `value_correlation` (default 0.3); every cost has one range, config `cost_low` / `cost_high`, independent of value. Each range is a two-piece normal matched to its P90 / P50 / P10 (skewed ranges move the mean). The NPV's mean and standard deviation are exact; P90 / P10 = mean ∓ 1.28 sd (within ~1-3% of a 200,000-draw simulation on the sample workbook). Only cash flows from the valuation year on are uncertain. Shown in the headline (P90, P10, expected), the Value view (whiskers and a P90–P10 column per kind), the audit workbook and the Frontier.
- **Frontier and uncertainty**: beside investment vs NPV (with the P90–P10 band of the frontier), a second chart plots each combination's **expected NPV against its uncertainty**, half its NPV range, (P10 − P90) / 2, with diagonals at expected NPV : uncertainty of 1:0.5, 1:1 and 1:2 (below 1:1 the low case tends to lose money) and the risk frontier: the highest expected NPV for each level of uncertainty. The frontier search also follows this frontier. The selected combination shows its P90 / P10, expected NPV and chance of a negative NPV.
- **Target realisation** is always a Scenario slider (overall achievement of the values), even when the config does not mark it as a lever.
- **Yearly budget cap** (Scenario → Levers): spend (capex, people and opex of the enablers in scope) stays under the cap every year from the valuation date. Enablers are placed prerequisites first, earliest plan start first, each at the first quarter where its build and the opex after it fit; dependents are delayed at least as much as what they need; durations, teams and costs are unchanged and enablers already under way stay put. If the scope does not fit by the horizon the view says which years are over. Every view follows the levelled dates; the Frontier stays uncapped and acceleration is off while the cap is on.
- **History and basis**: past enablers and milestones (e.g. 2022–2026) load with their real cost; process `start_level` and metric `value_past_musd` give them value. The Scenario view's **Figures** switch shows figures *point forward* from config `valuation_year` (earlier costs sunk, value already reached is the baseline, opex of systems already built still counts, so yearly cost matches the budget) or *since the start* of the history. NPV is in money of the valuation date in both (earlier years compounded). Without `valuation_year` the model works as before. Enablers live before the valuation date are never accelerated.
- **Audit workbook** (Scenario → export detail): About (headline and formulas), Cashflow (year by year: value, capex, people by kind, opex, net, cumulative, discount factor, discounted net; totals), Assumptions (scenario vs base), Targets, Value_by_metric and Value_steps (value, driver factor, realisation, curve, steps and their shares), Value_by_year, Cost_by_enabler (inputs, scope factor, resources, schedule), Cost_by_year (enabler × year × cost type and FTE), Milestones, Resources. Every Cashflow total can be rebuilt from the detail sheets.
- **Acceleration**: time-cost law per enabler: shortening it to a share c of its duration multiplies the cost of the shortened part by c^(−1/scalability), so half the time costs 2× when linear (scalability 1), 4× at 0.5 and 5.7× at 0.4. It takes r = c^(−(1+s)/s) times the people (duration × r^(−s/(1+s))). No enabler can be made more than `max_compression` (default 25%) shorter than its plan, however many resources (the 'impossible zone' of schedule compression, as in COCOMO II and Putnam). The extra people (r − 1 times the team) are partners, paid at the FTE cost plus the partner premium, and only arrive `mobilisation_years` (default one quarter) after the valuation date; until then the enabler runs at plan pace. Both are optional rows of the config sheet. By default (`free_moves` 0) an enabler only starts earlier than planned when what it needs finishes earlier, keeping the plan gap: the plan's start dates are taken to reflect capacity. With `free_moves` 1 the solver first closes plan gaps at no cost. An enabler already under way at the valuation date keeps the plan for the part already built; only the rest is shortened and paid at the new rate. Dependents follow their prerequisites: when a prerequisite goes live earlier, they start earlier by the same amount (an enabler is only live once everything it needs is). Nothing moves before the valuation date, and starts never move later.
- **Acceleration curve** (Roadmap → Acceleration): for 1, 2, … quarters earlier than the planned delivery of the last milestone in scope, the target-date solver finds the cheapest way to have every milestone in scope ready by then. The chart shows, on one $ axis, the additional investment (capex + people, against the plan) each extra quarter costs and the cumulative NPV change against the plan (net of all costs, same horizon, discounted), up to the first date out of reach and what limits it. The highest point of the NPV line is the optimum (circled). The table adds the totals, earlier opex and the NPV step of each quarter. It follows the scenario levers, maturity targets and the Roadmap scope, and is computed only while the view is open.
- **Target date / due dates**: for each milestone in scope, by deadline, the solver first starts the enablers it needs (and their prerequisites) as soon as possible, then adds the least resources (up to the resource-multiplier maximum), then gives back whatever is not needed. Milestones still out of reach are listed with their critical path and why each step cannot go faster (history, under way, rigid, one quarter, resource limit).
- **Frontier**: exact enumeration up to 500,000 combinations, with the same formulas, on plan resources and the Scenario levers. On the ROI chart, portfolios under 5% of the largest investment sit on the top edge (labelled) so they don't flatten the rest. Costs are precomputed per enabler and switched on by the lowest milestone level that needs them; a metric's value is precomputed for every combination of the few processes whose milestones move it. 65,536 combinations take about half a second.
  Above that (combinations grow as 4-5 to the power of the number of processes: 20 processes give about 10^12), the frontier is **sampled**: (1) a 100,000-point Latin hypercube sample, in which every level of every process appears equally often, feeds the density cloud; (2) anchors cover both ends of the range (all at current, all at M5, the base, each process raised or held back alone); (3) a frontier search moves every frontier point one process at a time to each other level, evaluates the new combinations and repeats until the frontier stops changing. The frontier lives at the edge of the cloud, where a random sample is thin: on the 8-process workbook, 500 sampled points plus the search reproduce the exact 65,536-combination frontier, while 10,000 sampled points without it miss 10% of it. A 20-process roadmap takes about 2 seconds the first time for a set of levers; changing maturity targets afterwards only evaluates the new portfolio. The scenario's own targets are always evaluated and shown, even when not in the sample. The sample uses a fixed seed, so the chart is the same on every run.

## Data

One Excel workbook (`ROADMAP_INPUT_XLSX`, default `inst/extdata/roadmap_input.xlsx`), one sheet per table. Levels are written `M1`…`M5` (a plain number is accepted).

```
process            (id, name, owner, current_level, target_level, start_level)
milestone          (id, process_id, name, due [YYYY-MM], level)
metric             (id, process_id, name, unit, baseline, target [at M5], value_musd [current → M5],
                    value_driver, curve_id, value_low, value_high [optional: P90/P10 x estimate],
                    metric_group [optional: kind of metric for the Value view])
metric_milestone   (metric_id, milestone_id)                     -- several milestones can move one metric
curve              (id, name, m1, m2, m3, m4, m5 [% of impact], description)   -- optional: defaults
concept            (id, name, enabler_group [people|digital|data|infra], subgroup,
                    fte_internal [dedicated team], fte_sme [part-time experts, FTE-equivalent; optional], fte_partner)
enabler            (id, concept_id, name, level, start_q, end_q, capex_musd, opex_musd_yr,
                    cost_basis [fixed|per_process], scalability, process_exponent)
milestone_enabler  (milestone_id, enabler_id, weight)            -- milestone requires enabler
enabler_dependency (enabler_id, requires_id)                     -- prerequisites (foundations)
config             (key, label, unit, value, min, max, step, …, is_pct, in_sensitivity = lever, description)
levels             (reference: M1–M5 names and descriptions; not read)
```

Your roadmap `data/roadmap_input_v1.xlsx` is converted to v3. **Amber cells are proposals to validate**:
- process `current_level` (M2 for all) and `target_level` (the highest milestone level);
- enabler `level`, proposed from what each enabler builds (e.g. data governance M2, integrated workflows and ROC M3, agentic AI M4, iROC and scenario optimisation M5);
- results with a measure became **metrics** with a proposed curve (production → diminishing returns, headcount ratios → threshold, cycle times / NPT / CoS → S-curve); `target` and `value_musd` now mean *at M5*;
- each metric's enablers were grouped by level into **milestones** of its process (existing milestones of the same process and level were reused: e.g. *200 wells per engineer* at M4, *250 wells per engineer* at M5); generated milestones are named "*metric: level (Mn)*" and take the metric's due date. The `source` column says where each row comes from.

The sample workbook was converted the same way; its shared result (unplanned downtime) now belongs to its lead process and is moved by the predictive-maintenance milestone of asset maintenance.

## What changed from v2

- **Digital maturity** on processes (current, target), milestones and enablers; the target is a scenario variable.
- **Milestones and metrics are separate again**: milestones are the step changes (level, due date, enablers); metrics carry the value and an **impact curve**. `result`, `result_enabler` and `result_process` are replaced by `milestone`, `metric`, `metric_milestone`, `milestone_enabler` and `curve`.
- **Frontier tab** and **Method** (formerly Model) with the maturity framework.

## Editor

> Not yet updated to the v3 data model (planned after the dashboard iterations); on this branch it still expects v2 workbooks.

A companion app to build and edit the roadmap without touching Excel cell by cell. It works on a **copy**: import, edit, export. It never writes the workbook the roadmap app reads.

| Step | What you do |
|---|---|
| **1 · Start** | Import a workbook (filled template, agent output, previous export), open a copy of the app's current workbook, or start empty. Download the empty template. Import problems are listed but don't block editing. |
| **2 · Items** | Add, edit, duplicate and delete processes, results, concepts and enablers: dates, value, measure, capex, opex, cost basis, scalability, FTE. Renaming an ID updates every reference; deleting removes the item's connections. |
| **3 · Connections** | Drag one box onto another. Enabler → result: the result requires it. Enabler → enabler: the second needs the first (loops are refused, with the path). Result → process: share the result. Enabler → concept: move it. Click a box to focus its links, click a line to set its weight or share, or remove it (Delete). |
| **4 · Check & export** | Problems that would stop the roadmap app, then the headline and warnings (late results, late foundations) from the same model. Download the workbook (README, tables, config). |

Undo (Ctrl+Z) covers every change; the header shows unsaved changes and the browser warns before leaving. Each session has its own copy, so a few editors can work at once; whoever publishes replaces the app's workbook with an export.

```r
shiny::runApp("editor_app.R")                  # local
# Posit Connect: deploy the repository again (app.R) and set ROADMAP_APP=editor
```

## Code

```
R/
  data_access.R      Excel input (read, validate, export) and database
  config.R           config sheet (levers and fixed assumptions)
  fct_graph.R        dependency graph, metric links, validation, date and level checks
  fct_model.R        concepts → enabler FTE, schedule, maturity scope, metric curves, cost, value, solver
  fct_frontier.R     enumeration or sampling of maturity targets, efficient frontier, chart
  fct_payload.R      data for the browser canvas
  fct_detail.R       detail panel
  fct_views.R        headline figures, SVG charts, logic diagram, levels and curves
  fct_timing.R       scenario vs base
  mod_roadmap_*, mod_scenario_*, mod_frontier_*, mod_model_*   one ui / server pair per view
  run_editor.R       editor app: shell, shared state, undo
  editor_data.R      editor operations: items, connections, board payload, import
  fct_editor_views.R editor lists, relations, link descriptions, model check
  mod_edit_start_*, mod_edit_items_*, mod_edit_board_*, mod_edit_export_*   editor steps
inst/app/www/        styles.css, roadmap.js (chronogram, value chain, client-side), frontier.js
inst/editor/www/     editor.css, editor.js (drag-to-connect board)
app.R, editor_app.R  launch files (roadmap app, editor)
docs/data_authoring_guide.md   how the authoring agent formats the data
```

### Run

```r
# install.packages(c("shiny", "DBI", "duckdb", "jsonlite", "readxl", "writexl", "pins", "testthat", "pkgload"))
pkgload::load_all(); run_app()        # or: shiny::runApp()
devtools::test()
```

### Environment variables

| Variable | Purpose | Default |
|---|---|---|
| `ROADMAP_INPUT_XLSX` | Input workbook, one sheet per table | `inst/extdata/roadmap_input.xlsx` |
| `ROADMAP_DB_PATH` | DuckDB file (reloaded from the workbook at every start) | in-memory |
| `ROADMAP_DB_DRIVER` | `duckdb`, `sqlite` or `auto` | `auto` |
| `ROADMAP_PINS_BOARD` | `connect` or `folder` to read the config from a pin instead of the config sheet | config sheet |
| `ROADMAP_PINS_PATH` | folder for a folder board | |
| `ROADMAP_APP` | `editor` makes `app.R` serve the editor (second Connect deployment) | roadmap app |

On Posit Connect the signed-in user is shown in the header; there is no access split inside the app (control access with the Connect content settings).

### Performance

Data, graph and config load once per R process and are shared by sessions. The canvas renders in the browser (clicks, highlighting, hover and view switching never call R); R sends a new payload only when the scope, the search or the scenario (levers, maturity targets) changes. The frontier is cached per set of levers.
