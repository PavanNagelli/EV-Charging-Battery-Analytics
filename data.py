import os

import pandas as pd
import streamlit as st

conn = st.connection("snowflake", ttl=os.getenv("SNOWFLAKE_CONNECTION_TTL"))

TTL = "1h"


@st.cache_data(ttl=TTL)
def executive_kpis() -> pd.DataFrame:
    return conn.query(
        """
        SELECT total_sessions, completed_sessions, completion_rate_pct, total_energy_kwh, total_revenue,
               avg_revenue_per_kwh, avg_duration_min, peak_hour_share_pct, active_vehicles, active_stations,
               active_customers, first_session_date, last_session_date, latest_month, revenue_mom_pct, sessions_mom_pct
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_EXECUTIVE_KPIS
        """
    )


@st.cache_data(ttl=TTL)
def monthly_performance() -> pd.DataFrame:
    return conn.query(
        """
        SELECT session_month, sessions, completed_sessions, completion_rate_pct, energy_kwh, revenue,
               avg_duration_min, active_vehicles, active_customers, revenue_mom_pct, cumulative_revenue
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_MONTHLY_PERFORMANCE
        ORDER BY session_month
        """
    )


@st.cache_data(ttl=TTL)
def daily_trend() -> pd.DataFrame:
    return conn.query(
        """
        SELECT session_date, sessions, energy_kwh, revenue, revenue_7d_avg
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_DAILY_TREND
        ORDER BY session_date
        """
    )


@st.cache_data(ttl=TTL)
def city_performance() -> pd.DataFrame:
    return conn.query(
        """
        SELECT city, stations, sessions, completion_rate_pct, energy_kwh, revenue, revenue_per_station, customers
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_CITY_PERFORMANCE
        ORDER BY revenue DESC
        """
    )


@st.cache_data(ttl=TTL)
def station_scorecard() -> pd.DataFrame:
    return conn.query(
        """
        SELECT station_id, station_name, city, charger_type, max_power_kw, station_status, sessions,
               energy_kwh, revenue, utilization_pct, failure_rate_pct, revenue_per_session,
               power_efficiency_pct, revenue_rank, performance_tier
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_STATION_SCORECARD
        ORDER BY revenue_rank
        """
    )


@st.cache_data(ttl=TTL)
def charger_types() -> pd.DataFrame:
    return conn.query(
        """
        SELECT charger_type, stations, sessions, completion_rate_pct, avg_duration_min, avg_energy_kwh,
               avg_power_kw, avg_cost_per_kwh, revenue, revenue_share_pct
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_CHARGER_TYPE_ANALYSIS
        ORDER BY revenue DESC
        """
    )


@st.cache_data(ttl=TTL)
def demand_heatmap() -> pd.DataFrame:
    return conn.query(
        """
        SELECT station_city, charger_type, day_of_week, session_hour, sessions, energy_kwh, revenue
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_DEMAND_HEATMAP
        """
    )


@st.cache_data(ttl=TTL)
def vehicle_usage() -> pd.DataFrame:
    return conn.query(
        """
        SELECT brand, vehicle_type, vehicles, sessions, energy_kwh, avg_energy_per_session,
               avg_duration_min, revenue, avg_capacity_kwh
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_VEHICLE_USAGE
        """
    )


@st.cache_data(ttl=TTL)
def battery_risk() -> pd.DataFrame:
    return conn.query(
        """
        SELECT vehicle_id, brand, model, vehicle_type, vehicle_age_years, battery_capacity_kwh, customer_name,
               latest_soh_pct, soh_change_per_month, avg_temp_c, max_temp_c, max_cycles,
               usable_capacity_kwh, health_band, risk_level
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_BATTERY_RISK
        """
    )


@st.cache_data(ttl=TTL)
def brand_benchmark() -> pd.DataFrame:
    return conn.query(
        """
        SELECT brand, vehicles, avg_capacity_kwh, avg_latest_soh_pct, avg_soh_change_per_month,
               avg_temp_c, avg_cycles, high_risk_vehicles, high_risk_pct
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_BRAND_BATTERY_BENCHMARK
        ORDER BY avg_latest_soh_pct DESC
        """
    )


@st.cache_data(ttl=TTL)
def battery_trend() -> pd.DataFrame:
    return conn.query(
        """
        SELECT month, brand, avg_soh_pct, avg_temp_c, avg_cycles, readings
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_BATTERY_MONTHLY_TREND
        ORDER BY month
        """
    )


@st.cache_data(ttl=TTL)
def energy_grid_monthly() -> pd.DataFrame:
    return conn.query(
        """
        SELECT month, city, grid_source, total_energy_kwh, max_peak_load_kw, avg_load_factor_pct
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_ENERGY_GRID_MONTHLY
        ORDER BY month
        """
    )


@st.cache_data(ttl=TTL)
def renewable_share() -> pd.DataFrame:
    return conn.query(
        """
        SELECT month, total_energy_kwh, solar_kwh, hybrid_kwh, grid_kwh, solar_share_pct, clean_share_pct
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_RENEWABLE_SHARE
        ORDER BY month
        """
    )


@st.cache_data(ttl=TTL)
def station_energy() -> pd.DataFrame:
    return conn.query(
        """
        SELECT station_name, city, charger_type, max_power_kw, total_energy_kwh, max_peak_load_kw,
               avg_load_factor_pct, peak_vs_capacity_pct, clean_share_pct
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_STATION_ENERGY_UTILIZATION
        ORDER BY total_energy_kwh DESC
        """
    )


@st.cache_data(ttl=TTL)
def customer_rfm() -> pd.DataFrame:
    return conn.query(
        """
        SELECT customer_id, customer_name, city, state, customer_segment, vehicles, sessions,
               lifetime_spend, avg_session_spend, recency_days, rfm_score, customer_tier
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_CUSTOMER_RFM
        """
    )


@st.cache_data(ttl=TTL)
def segment_performance() -> pd.DataFrame:
    return conn.query(
        """
        SELECT customer_segment, customers, sessions, revenue, avg_spend_per_customer,
               avg_sessions_per_customer, avg_recency_days, revenue_share_pct
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_SEGMENT_PERFORMANCE
        ORDER BY revenue DESC
        """
    )


@st.cache_data(ttl="10m")
def pipeline_health() -> pd.DataFrame:
    return conn.query(
        """
        SELECT layer, entity, runs, successful_runs, failed_runs, total_rows_inserted,
               total_rows_updated, last_run_at, last_status, last_error
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_PIPELINE_HEALTH
        ORDER BY layer, entity
        """
    )


@st.cache_data(ttl="10m")
def data_quality() -> pd.DataFrame:
    return conn.query(
        """
        SELECT entity, total_rows, valid_rows,
               ROUND(valid_rows / NULLIF(total_rows, 0) * 100, 2) valid_pct
        FROM EV_ANALYTICS_DB.ANALYTICS.VW_DATA_QUALITY
        ORDER BY entity
        """
    )


def clear_all():
    st.cache_data.clear()
