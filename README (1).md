# EV Charging & Battery Analytics Platform

An end-to-end medallion data platform on Snowflake for EV charging sessions, battery health and station energy. CSV files land in Azure Blob Storage and are ingested with Snowpipe. They are cleaned in SILVER, modeled into a star schema in GOLD, aggregated in an ANALYTICS layer, and shown in a multi-page Streamlit dashboard.

## Architecture

```
Azure Blob (evdata/*.csv)
        │  External stage + Snowpipe
        ▼
BRONZE   raw VARCHAR tables, pipes, append-only streams, pipe load audit
        │  SP_BRONZE_TO_SILVER (MERGE, typing, dedupe, DQ flags)
        ▼
SILVER   typed and cleansed tables, change streams
        │  SP_SILVER_TO_GOLD (Snowpark Python MERGE)
        ▼
GOLD     DIM_CUSTOMER, DIM_VEHICLE, DIM_STATION,
         FACT_CHARGING_SESSION, FACT_BATTERY_HEALTH, FACT_ENERGY_CONSUMPTION
        │  Views
        ▼
ANALYTICS  business KPIs, scorecards, risk, RFM, pipeline health
        │
        ▼
Streamlit dashboard (ev_dashboard)
```

Orchestration runs as a task DAG: `TASK_EV_ROOT` (every 15 minutes, refreshes pipes and audits loads) → `TASK_EV_BRONZE_TO_SILVER` (runs when raw streams have data) → `TASK_EV_SILVER_TO_GOLD`. Every step writes to `AUDIT.PROCESS_LOG`.

## Project Structure

```
ev_project/
├── README.md
└── sql/
    ├── 01_setup_warehouse_integration_stage.sql
    ├── 02_bronze_raw_pipes_audit_streams.sql
    ├── 03_silver_tables_procedure_streams.sql
    ├── 04_gold_dims_facts_procedure_views.sql
    ├── 05_tasks_orchestration.sql
    └── 06_analytics_layer.sql
ev_dashboard/
├── snowflake.yml
├── pyproject.toml
├── .streamlit/config.toml
├── streamlit_app.py
├── data.py
└── app_pages/
    ├── overview.py
    ├── stations.py
    ├── battery.py
    ├── energy.py
    ├── customers.py
    └── pipeline.py
```

## Snowflake Objects

| Layer | Schema | Objects |
| --- | --- | --- |
| Setup | - | `EV_WH` warehouse, `EV_ANALYTICS_DB`, `AZURE_S3_TEST` storage integration, `EV_CSV_FORMAT`, `EV_AZURE_STAGE` |
| Bronze | `BRONZE` | 6 `RAW_*` tables, 6 `PIPE_*` pipes, 6 `STR_RAW_*` streams, `SP_REFRESH_PIPES` |
| Silver | `SILVER` | `CUSTOMERS`, `VEHICLES`, `CHARGING_STATIONS`, `CHARGING_SESSIONS`, `BATTERY_HEALTH`, `ENERGY_CONSUMPTION`, 6 `STR_SLV_*` streams, `SP_BRONZE_TO_SILVER` |
| Gold | `GOLD` | 3 dimensions, 3 facts, `SP_SILVER_TO_GOLD` |
| Analytics | `ANALYTICS` | 19 analytical views |
| Audit | `AUDIT` | `PIPE_LOAD_AUDIT`, `PROCESS_LOG`, `SP_AUDIT_PIPE_LOADS` |

## Data Transformation Rules

- **Bronze**: every business column lands as VARCHAR together with file name, row number and load timestamp.
- **Silver**: TRIM/UPPER/INITCAP standardization, `TRY_TO_*` typing, COALESCE defaults, deduplication on the business key (latest load wins), MERGE upsert, an `is_valid` data quality flag, and derived columns such as `tenure_days`, `vehicle_age_years`, `cost_per_kwh`, `avg_power_kw` and `health_band`.
- **Gold**: only valid inserted rows are merged. Sessions are enriched with `customer_id` and an `is_peak_hour` flag (17:00 to 21:00). Energy records get a `load_factor_pct`.

## Analytics Layer

| View | Description |
| --- | --- |
| `VW_SESSION_ENRICHED` | Session fact joined to station, vehicle and customer dimensions |
| `VW_EXECUTIVE_KPIS` | Headline KPIs with month-over-month revenue and session change |
| `VW_MONTHLY_PERFORMANCE` | Monthly sessions, revenue, completion rate, MoM change and cumulative revenue |
| `VW_DAILY_TREND` | Daily sessions, energy and revenue with a 7-day rolling revenue average |
| `VW_DEMAND_HEATMAP` | Sessions by city, charger type, weekday and hour |
| `VW_STATION_SCORECARD` | Station utilization, failure rate, power efficiency, rankings and performance tier |
| `VW_CHARGER_TYPE_ANALYSIS` | Charger type comparison with revenue share |
| `VW_CITY_PERFORMANCE` | City-level stations, sessions, revenue and revenue per station |
| `VW_VEHICLE_USAGE` | Charging behavior by brand and vehicle type |
| `VW_BATTERY_RISK` | Per-vehicle latest SoH, degradation slope, usable capacity, health band and risk level |
| `VW_BRAND_BATTERY_BENCHMARK` | Brand-level battery health and high-risk share |
| `VW_BATTERY_MONTHLY_TREND` | Monthly SoH, temperature and cycles by brand |
| `VW_ENERGY_GRID_MONTHLY` | Monthly energy and peak load by city and grid source |
| `VW_RENEWABLE_SHARE` | Monthly solar and clean (solar + hybrid) energy share |
| `VW_STATION_ENERGY_UTILIZATION` | Station energy, load factor, peak vs capacity and clean share |
| `VW_CUSTOMER_RFM` | Recency, frequency and monetary scoring with customer tiers |
| `VW_SEGMENT_PERFORMANCE` | Revenue and engagement by customer segment |
| `VW_PIPELINE_HEALTH` | Run counts, failures and last status per layer and entity |
| `VW_DATA_QUALITY` | Valid vs total rows for each Silver table |

### Business Rules

- **Battery risk**: High when SoH < 70%, or SoH < 80% with average temperature > 40°C. Medium when SoH < 80%, temperature > 40°C or cycles > 1500. Otherwise Low.
- **Health band**: Excellent ≥ 90%, Good ≥ 80%, Fair ≥ 70%, Poor < 70%.
- **Customer tier**: built from R/F/M quintiles: Champion, Loyal, At Risk, Hibernating, Potential.
- **Station tier**: top revenue quartile is Top Performer, bottom quartile is Underperformer.
- **Utilization**: charging hours divided by the hours in the observed date span.

## Dashboard

| Page | Content |
| --- | --- |
| Executive Overview | KPI cards, monthly revenue, sessions vs completion rate, daily revenue trend, city table |
| Stations & Demand | City and charger filters, charger revenue share, performance tiers, demand heatmap, station scorecard, vehicle usage |
| Battery Health | Brand filter, risk distribution, health bands, SoH trend, temperature vs SoH, at-risk vehicles |
| Energy & Grid | Grid source mix, clean energy trend, city energy, station utilization |
| Customers | RFM tiers, segment revenue share, recency vs spend, top customers |
| Pipeline Health | Run status per layer, process log summary, Silver data quality, data refresh button |

Query results are cached for one hour (ten minutes for pipeline pages). **Refresh data** clears the cache.

## Deployment

1. Run the SQL scripts in order, `01` through `06`, as `ACCOUNTADMIN` on `EV_WH`.
2. After `01`, grant the Snowflake Azure app access to the storage container by running `DESC STORAGE INTEGRATION` and opening the consent URL.
3. Load existing files with `CALL EV_ANALYTICS_DB.BRONZE.SP_REFRESH_PIPES();`, or run the DAG once with `EXECUTE TASK EV_ANALYTICS_DB.AUDIT.TASK_EV_ROOT;`.
4. Resume the tasks, children first:
   ```sql
   ALTER TASK EV_ANALYTICS_DB.AUDIT.TASK_EV_SILVER_TO_GOLD RESUME;
   ALTER TASK EV_ANALYTICS_DB.AUDIT.TASK_EV_BRONZE_TO_SILVER RESUME;
   ALTER TASK EV_ANALYTICS_DB.AUDIT.TASK_EV_ROOT RESUME;
   ```
5. Open `ev_dashboard/streamlit_app.py` in Snowsight Workspaces and click **Run**. The app uses `EV_WH` and `SYSTEM_COMPUTE_POOL_CPU`.

## Monitoring

```sql
SELECT * FROM EV_ANALYTICS_DB.AUDIT.PROCESS_LOG ORDER BY log_id DESC;
SELECT * FROM EV_ANALYTICS_DB.AUDIT.PIPE_LOAD_AUDIT ORDER BY audited_at DESC;
SELECT * FROM EV_ANALYTICS_DB.ANALYTICS.VW_PIPELINE_HEALTH;
SELECT * FROM TABLE(EV_ANALYTICS_DB.INFORMATION_SCHEMA.TASK_HISTORY()) ORDER BY scheduled_time DESC;
```

## Data Volumes

| Table | Rows |
| --- | --- |
| DIM_CUSTOMER | 8,000 |
| DIM_VEHICLE | 1,000 |
| DIM_STATION | 100 |
| FACT_CHARGING_SESSION | 50,000 |
| FACT_BATTERY_HEALTH | 30,000 |
| FACT_ENERGY_CONSUMPTION | 20,000 |
