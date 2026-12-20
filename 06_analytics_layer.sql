USE ROLE ACCOUNTADMIN;
USE WAREHOUSE EV_WH;
CREATE SCHEMA IF NOT EXISTS EV_ANALYTICS_DB.ANALYTICS;
USE SCHEMA EV_ANALYTICS_DB.ANALYTICS;

CREATE OR REPLACE VIEW VW_SESSION_ENRICHED AS
SELECT f.session_id, f.session_date, DATE_TRUNC('month', f.session_date) session_month,
       f.session_hour, DAYNAME(f.session_date) day_of_week, f.is_peak_hour,
       f.start_time, f.end_time, f.charging_duration_minutes, f.energy_consumed_kwh,
       f.charging_cost, f.cost_per_kwh, f.avg_power_kw, f.session_status,
       f.session_status = 'Completed' is_completed,
       s.station_id, s.station_name, s.city station_city, s.charger_type, s.max_power_kw, s.station_status,
       v.vehicle_id, v.brand, v.model, v.vehicle_type, v.battery_capacity_kwh, v.vehicle_age_years,
       c.customer_id, c.customer_name, c.customer_segment, c.city customer_city, c.state customer_state
FROM EV_ANALYTICS_DB.GOLD.FACT_CHARGING_SESSION f
LEFT JOIN EV_ANALYTICS_DB.GOLD.DIM_STATION s ON f.station_id = s.station_id
LEFT JOIN EV_ANALYTICS_DB.GOLD.DIM_VEHICLE v ON f.vehicle_id = v.vehicle_id
LEFT JOIN EV_ANALYTICS_DB.GOLD.DIM_CUSTOMER c ON f.customer_id = c.customer_id;

CREATE OR REPLACE VIEW VW_EXECUTIVE_KPIS AS
WITH m AS (
  SELECT session_month, COUNT(*) sessions, SUM(energy_consumed_kwh) energy_kwh, SUM(charging_cost) revenue
  FROM VW_SESSION_ENRICHED GROUP BY session_month
), last2 AS (
  SELECT * FROM m QUALIFY ROW_NUMBER() OVER (ORDER BY session_month DESC) <= 2
)
SELECT COUNT(*) total_sessions,
       COUNT_IF(is_completed) completed_sessions,
       ROUND(COUNT_IF(is_completed) / NULLIF(COUNT(*), 0) * 100, 2) completion_rate_pct,
       ROUND(SUM(energy_consumed_kwh), 2) total_energy_kwh,
       ROUND(SUM(charging_cost), 2) total_revenue,
       ROUND(SUM(charging_cost) / NULLIF(SUM(energy_consumed_kwh), 0), 2) avg_revenue_per_kwh,
       ROUND(AVG(charging_duration_minutes), 1) avg_duration_min,
       ROUND(COUNT_IF(is_peak_hour) / NULLIF(COUNT(*), 0) * 100, 2) peak_hour_share_pct,
       COUNT(DISTINCT vehicle_id) active_vehicles,
       COUNT(DISTINCT station_id) active_stations,
       COUNT(DISTINCT customer_id) active_customers,
       MIN(session_date) first_session_date,
       MAX(session_date) last_session_date,
       (SELECT MAX_BY(session_month, session_month) FROM last2) latest_month,
       (SELECT ROUND((MAX_BY(revenue, session_month) / NULLIF(MIN_BY(revenue, session_month), 0) - 1) * 100, 2) FROM last2) revenue_mom_pct,
       (SELECT ROUND((MAX_BY(sessions, session_month) / NULLIF(MIN_BY(sessions, session_month), 0) - 1) * 100, 2) FROM last2) sessions_mom_pct
FROM VW_SESSION_ENRICHED;

CREATE OR REPLACE VIEW VW_MONTHLY_PERFORMANCE AS
SELECT session_month,
       COUNT(*) sessions,
       COUNT_IF(is_completed) completed_sessions,
       ROUND(COUNT_IF(is_completed) / NULLIF(COUNT(*), 0) * 100, 2) completion_rate_pct,
       ROUND(SUM(energy_consumed_kwh), 2) energy_kwh,
       ROUND(SUM(charging_cost), 2) revenue,
       ROUND(AVG(charging_duration_minutes), 1) avg_duration_min,
       COUNT(DISTINCT vehicle_id) active_vehicles,
       COUNT(DISTINCT customer_id) active_customers,
       ROUND((SUM(charging_cost) / NULLIF(LAG(SUM(charging_cost)) OVER (ORDER BY session_month), 0) - 1) * 100, 2) revenue_mom_pct,
       ROUND(SUM(SUM(charging_cost)) OVER (ORDER BY session_month), 2) cumulative_revenue
FROM VW_SESSION_ENRICHED
GROUP BY session_month;

CREATE OR REPLACE VIEW VW_DEMAND_HEATMAP AS
SELECT station_city, charger_type, day_of_week, session_hour, is_peak_hour,
       COUNT(*) sessions, ROUND(SUM(energy_consumed_kwh), 2) energy_kwh, ROUND(SUM(charging_cost), 2) revenue
FROM VW_SESSION_ENRICHED
GROUP BY ALL;

CREATE OR REPLACE VIEW VW_STATION_SCORECARD AS
WITH span AS (
  SELECT GREATEST(DATEDIFF('day', MIN(session_date), MAX(session_date)) + 1, 1) days
  FROM EV_ANALYTICS_DB.GOLD.FACT_CHARGING_SESSION
), base AS (
  SELECT s.station_id, s.station_name, s.city, s.charger_type, s.max_power_kw, s.station_status,
         COUNT(f.session_id) sessions,
         COUNT_IF(f.session_status = 'Completed') completed_sessions,
         ROUND(SUM(f.energy_consumed_kwh), 2) energy_kwh,
         ROUND(SUM(f.charging_cost), 2) revenue,
         ROUND(SUM(f.charging_duration_minutes) / 60, 1) charging_hours,
         ROUND(AVG(f.avg_power_kw), 2) avg_power_kw,
         COUNT(DISTINCT f.vehicle_id) unique_vehicles
  FROM EV_ANALYTICS_DB.GOLD.DIM_STATION s
  LEFT JOIN EV_ANALYTICS_DB.GOLD.FACT_CHARGING_SESSION f ON s.station_id = f.station_id
  GROUP BY ALL
)
SELECT b.*,
       ROUND(b.charging_hours / (span.days * 24) * 100, 2) utilization_pct,
       ROUND((b.sessions - b.completed_sessions) / NULLIF(b.sessions, 0) * 100, 2) failure_rate_pct,
       ROUND(b.revenue / NULLIF(b.sessions, 0), 2) revenue_per_session,
       ROUND(b.avg_power_kw / NULLIF(b.max_power_kw, 0) * 100, 2) power_efficiency_pct,
       RANK() OVER (ORDER BY b.revenue DESC NULLS LAST) revenue_rank,
       RANK() OVER (PARTITION BY b.city ORDER BY b.revenue DESC NULLS LAST) city_revenue_rank,
       CASE WHEN NTILE(4) OVER (ORDER BY b.revenue) = 4 THEN 'Top Performer'
            WHEN NTILE(4) OVER (ORDER BY b.revenue) = 1 THEN 'Underperformer'
            ELSE 'Average' END performance_tier
FROM base b CROSS JOIN span;

CREATE OR REPLACE VIEW VW_CHARGER_TYPE_ANALYSIS AS
SELECT charger_type,
       COUNT(DISTINCT station_id) stations,
       COUNT(*) sessions,
       ROUND(COUNT_IF(is_completed) / NULLIF(COUNT(*), 0) * 100, 2) completion_rate_pct,
       ROUND(AVG(charging_duration_minutes), 1) avg_duration_min,
       ROUND(AVG(energy_consumed_kwh), 2) avg_energy_kwh,
       ROUND(AVG(avg_power_kw), 2) avg_power_kw,
       ROUND(AVG(cost_per_kwh), 2) avg_cost_per_kwh,
       ROUND(SUM(charging_cost), 2) revenue,
       ROUND(SUM(charging_cost) / NULLIF(SUM(SUM(charging_cost)) OVER (), 0) * 100, 2) revenue_share_pct
FROM VW_SESSION_ENRICHED
GROUP BY charger_type;

CREATE OR REPLACE VIEW VW_BATTERY_RISK AS
WITH r AS (
  SELECT b.vehicle_id,
         COUNT(*) readings,
         MIN(b.record_date) first_reading,
         MAX(b.record_date) last_reading,
         MAX_BY(b.battery_health_percentage, b.record_date) latest_soh_pct,
         MIN_BY(b.battery_health_percentage, b.record_date) first_soh_pct,
         ROUND(AVG(b.temperature_celsius), 1) avg_temp_c,
         MAX(b.temperature_celsius) max_temp_c,
         MAX(b.charge_cycles) max_cycles,
         ROUND(REGR_SLOPE(b.battery_health_percentage, DATEDIFF('day', '2000-01-01'::DATE, b.record_date)) * 30, 3) soh_change_per_month
  FROM EV_ANALYTICS_DB.GOLD.FACT_BATTERY_HEALTH b
  GROUP BY b.vehicle_id
)
SELECT v.vehicle_id, v.brand, v.model, v.vehicle_type, v.manufacturing_year, v.vehicle_age_years,
       v.battery_capacity_kwh, c.customer_id, c.customer_name, c.customer_segment,
       r.readings, r.first_reading, r.last_reading, r.first_soh_pct, r.latest_soh_pct,
       r.soh_change_per_month, r.avg_temp_c, r.max_temp_c, r.max_cycles,
       ROUND(v.battery_capacity_kwh * r.latest_soh_pct / 100, 2) usable_capacity_kwh,
       CASE WHEN r.latest_soh_pct >= 90 THEN 'Excellent' WHEN r.latest_soh_pct >= 80 THEN 'Good'
            WHEN r.latest_soh_pct >= 70 THEN 'Fair' ELSE 'Poor' END health_band,
       CASE WHEN r.latest_soh_pct < 70 OR (r.latest_soh_pct < 80 AND r.avg_temp_c > 40) THEN 'High'
            WHEN r.latest_soh_pct < 80 OR r.avg_temp_c > 40 OR r.max_cycles > 1500 THEN 'Medium'
            ELSE 'Low' END risk_level
FROM r
JOIN EV_ANALYTICS_DB.GOLD.DIM_VEHICLE v ON r.vehicle_id = v.vehicle_id
LEFT JOIN EV_ANALYTICS_DB.GOLD.DIM_CUSTOMER c ON v.customer_id = c.customer_id;

CREATE OR REPLACE VIEW VW_BRAND_BATTERY_BENCHMARK AS
SELECT brand,
       COUNT(*) vehicles,
       ROUND(AVG(battery_capacity_kwh), 1) avg_capacity_kwh,
       ROUND(AVG(latest_soh_pct), 2) avg_latest_soh_pct,
       ROUND(AVG(soh_change_per_month), 3) avg_soh_change_per_month,
       ROUND(AVG(avg_temp_c), 1) avg_temp_c,
       ROUND(AVG(max_cycles), 0) avg_cycles,
       COUNT_IF(risk_level = 'High') high_risk_vehicles,
       ROUND(COUNT_IF(risk_level = 'High') / NULLIF(COUNT(*), 0) * 100, 2) high_risk_pct
FROM VW_BATTERY_RISK
GROUP BY brand;

CREATE OR REPLACE VIEW VW_BATTERY_MONTHLY_TREND AS
SELECT DATE_TRUNC('month', b.record_date) month, v.brand,
       ROUND(AVG(b.battery_health_percentage), 2) avg_soh_pct,
       ROUND(AVG(b.temperature_celsius), 1) avg_temp_c,
       ROUND(AVG(b.charge_cycles), 0) avg_cycles,
       COUNT(*) readings
FROM EV_ANALYTICS_DB.GOLD.FACT_BATTERY_HEALTH b
JOIN EV_ANALYTICS_DB.GOLD.DIM_VEHICLE v ON b.vehicle_id = v.vehicle_id
GROUP BY ALL;

CREATE OR REPLACE VIEW VW_ENERGY_GRID_MONTHLY AS
SELECT DATE_TRUNC('month', e.record_date) month, s.city, e.grid_source,
       ROUND(SUM(e.total_energy_kwh), 2) total_energy_kwh,
       ROUND(MAX(e.peak_load_kw), 2) max_peak_load_kw,
       ROUND(AVG(e.load_factor_pct), 2) avg_load_factor_pct,
       COUNT(*) records
FROM EV_ANALYTICS_DB.GOLD.FACT_ENERGY_CONSUMPTION e
JOIN EV_ANALYTICS_DB.GOLD.DIM_STATION s ON e.station_id = s.station_id
GROUP BY ALL;

CREATE OR REPLACE VIEW VW_RENEWABLE_SHARE AS
SELECT month,
       ROUND(SUM(total_energy_kwh), 2) total_energy_kwh,
       ROUND(SUM(IFF(grid_source = 'Solar', total_energy_kwh, 0)), 2) solar_kwh,
       ROUND(SUM(IFF(grid_source = 'Hybrid', total_energy_kwh, 0)), 2) hybrid_kwh,
       ROUND(SUM(IFF(grid_source = 'Grid', total_energy_kwh, 0)), 2) grid_kwh,
       ROUND(SUM(IFF(grid_source = 'Solar', total_energy_kwh, 0)) / NULLIF(SUM(total_energy_kwh), 0) * 100, 2) solar_share_pct,
       ROUND(SUM(IFF(grid_source IN ('Solar', 'Hybrid'), total_energy_kwh, 0)) / NULLIF(SUM(total_energy_kwh), 0) * 100, 2) clean_share_pct
FROM VW_ENERGY_GRID_MONTHLY
GROUP BY month;

CREATE OR REPLACE VIEW VW_CUSTOMER_RFM AS
WITH ref AS (SELECT MAX(session_date) max_date FROM EV_ANALYTICS_DB.GOLD.FACT_CHARGING_SESSION),
agg AS (
  SELECT c.customer_id, c.customer_name, c.city, c.state, c.customer_segment, c.tenure_days,
         COUNT(DISTINCT f.vehicle_id) vehicles,
         COUNT(f.session_id) sessions,
         ROUND(SUM(f.energy_consumed_kwh), 2) energy_kwh,
         ROUND(SUM(f.charging_cost), 2) lifetime_spend,
         ROUND(AVG(f.charging_cost), 2) avg_session_spend,
         MAX(f.session_date) last_session_date
  FROM EV_ANALYTICS_DB.GOLD.DIM_CUSTOMER c
  JOIN EV_ANALYTICS_DB.GOLD.FACT_CHARGING_SESSION f ON c.customer_id = f.customer_id
  GROUP BY ALL
), scored AS (
  SELECT a.*, DATEDIFF('day', a.last_session_date, ref.max_date) recency_days,
         NTILE(5) OVER (ORDER BY DATEDIFF('day', a.last_session_date, ref.max_date) DESC) r_score,
         NTILE(5) OVER (ORDER BY a.sessions) f_score,
         NTILE(5) OVER (ORDER BY a.lifetime_spend) m_score
  FROM agg a CROSS JOIN ref
)
SELECT *, r_score + f_score + m_score rfm_score,
       CASE WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champion'
            WHEN f_score >= 4 AND m_score >= 3 THEN 'Loyal'
            WHEN r_score <= 2 AND f_score >= 3 THEN 'At Risk'
            WHEN r_score <= 2 THEN 'Hibernating'
            ELSE 'Potential' END customer_tier
FROM scored;

CREATE OR REPLACE VIEW VW_SEGMENT_PERFORMANCE AS
SELECT customer_segment,
       COUNT(*) customers,
       SUM(sessions) sessions,
       ROUND(SUM(lifetime_spend), 2) revenue,
       ROUND(AVG(lifetime_spend), 2) avg_spend_per_customer,
       ROUND(AVG(sessions), 1) avg_sessions_per_customer,
       ROUND(AVG(recency_days), 1) avg_recency_days,
       ROUND(SUM(lifetime_spend) / NULLIF(SUM(SUM(lifetime_spend)) OVER (), 0) * 100, 2) revenue_share_pct
FROM VW_CUSTOMER_RFM
GROUP BY customer_segment;

CREATE OR REPLACE VIEW VW_PIPELINE_HEALTH AS
SELECT layer, entity,
       COUNT(*) runs,
       COUNT_IF(status = 'SUCCESS') successful_runs,
       COUNT_IF(status = 'FAILED') failed_runs,
       SUM(COALESCE(rows_inserted, 0)) total_rows_inserted,
       SUM(COALESCE(rows_updated, 0)) total_rows_updated,
       MAX(end_ts) last_run_at,
       MAX_BY(status, end_ts) last_status,
       MAX_BY(error_message, end_ts) last_error
FROM EV_ANALYTICS_DB.AUDIT.PROCESS_LOG
GROUP BY layer, entity;

CREATE OR REPLACE VIEW VW_DAILY_TREND AS
SELECT session_date,
       COUNT(*) sessions,
       COUNT_IF(is_completed) completed_sessions,
       ROUND(SUM(energy_consumed_kwh), 2) energy_kwh,
       ROUND(SUM(charging_cost), 2) revenue,
       ROUND(AVG(charging_duration_minutes), 1) avg_duration_min,
       ROUND(AVG(SUM(charging_cost)) OVER (ORDER BY session_date ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 2) revenue_7d_avg
FROM VW_SESSION_ENRICHED
GROUP BY session_date;

CREATE OR REPLACE VIEW VW_CITY_PERFORMANCE AS
SELECT station_city city,
       COUNT(DISTINCT station_id) stations,
       COUNT(*) sessions,
       ROUND(COUNT_IF(is_completed) / NULLIF(COUNT(*), 0) * 100, 2) completion_rate_pct,
       ROUND(SUM(energy_consumed_kwh), 2) energy_kwh,
       ROUND(SUM(charging_cost), 2) revenue,
       ROUND(SUM(charging_cost) / NULLIF(COUNT(DISTINCT station_id), 0), 2) revenue_per_station,
       COUNT(DISTINCT customer_id) customers
FROM VW_SESSION_ENRICHED
GROUP BY station_city;

CREATE OR REPLACE VIEW VW_VEHICLE_USAGE AS
SELECT brand, vehicle_type,
       COUNT(DISTINCT vehicle_id) vehicles,
       COUNT(*) sessions,
       ROUND(SUM(energy_consumed_kwh), 2) energy_kwh,
       ROUND(AVG(energy_consumed_kwh), 2) avg_energy_per_session,
       ROUND(AVG(charging_duration_minutes), 1) avg_duration_min,
       ROUND(SUM(charging_cost), 2) revenue,
       ROUND(AVG(battery_capacity_kwh), 1) avg_capacity_kwh
FROM VW_SESSION_ENRICHED
GROUP BY ALL;

CREATE OR REPLACE VIEW VW_STATION_ENERGY_UTILIZATION AS
SELECT s.station_id, s.station_name, s.city, s.charger_type, s.max_power_kw,
       ROUND(SUM(e.total_energy_kwh), 2) total_energy_kwh,
       ROUND(MAX(e.peak_load_kw), 2) max_peak_load_kw,
       ROUND(AVG(e.load_factor_pct), 2) avg_load_factor_pct,
       ROUND(MAX(e.peak_load_kw) / NULLIF(s.max_power_kw, 0) * 100, 2) peak_vs_capacity_pct,
       ROUND(SUM(IFF(e.grid_source IN ('Solar', 'Hybrid'), e.total_energy_kwh, 0)) / NULLIF(SUM(e.total_energy_kwh), 0) * 100, 2) clean_share_pct
FROM EV_ANALYTICS_DB.GOLD.DIM_STATION s
JOIN EV_ANALYTICS_DB.GOLD.FACT_ENERGY_CONSUMPTION e ON s.station_id = e.station_id
GROUP BY s.station_id, s.station_name, s.city, s.charger_type, s.max_power_kw;

CREATE OR REPLACE VIEW VW_DATA_QUALITY AS
SELECT 'CUSTOMERS' entity, COUNT(*) total_rows, COUNT_IF(is_valid) valid_rows FROM EV_ANALYTICS_DB.SILVER.CUSTOMERS
UNION ALL SELECT 'VEHICLES', COUNT(*), COUNT_IF(is_valid) FROM EV_ANALYTICS_DB.SILVER.VEHICLES
UNION ALL SELECT 'CHARGING_STATIONS', COUNT(*), COUNT_IF(is_valid) FROM EV_ANALYTICS_DB.SILVER.CHARGING_STATIONS
UNION ALL SELECT 'CHARGING_SESSIONS', COUNT(*), COUNT_IF(is_valid) FROM EV_ANALYTICS_DB.SILVER.CHARGING_SESSIONS
UNION ALL SELECT 'BATTERY_HEALTH', COUNT(*), COUNT_IF(is_valid) FROM EV_ANALYTICS_DB.SILVER.BATTERY_HEALTH
UNION ALL SELECT 'ENERGY_CONSUMPTION', COUNT(*), COUNT_IF(is_valid) FROM EV_ANALYTICS_DB.SILVER.ENERGY_CONSUMPTION;
