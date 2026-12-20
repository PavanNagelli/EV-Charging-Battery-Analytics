USE ROLE ACCOUNTADMIN;
USE WAREHOUSE EV_WH;
USE SCHEMA EV_ANALYTICS_DB.GOLD;

CREATE OR REPLACE TABLE DIM_CUSTOMER (
  customer_id VARCHAR PRIMARY KEY, customer_name VARCHAR, city VARCHAR, state VARCHAR, signup_date DATE,
  customer_segment VARCHAR, tenure_days NUMBER, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE DIM_VEHICLE (
  vehicle_id VARCHAR PRIMARY KEY, customer_id VARCHAR, brand VARCHAR, model VARCHAR, battery_capacity_kwh NUMBER(8,2),
  manufacturing_year NUMBER, vehicle_age_years NUMBER, vehicle_type VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE DIM_STATION (
  station_id VARCHAR PRIMARY KEY, station_name VARCHAR, city VARCHAR, charger_type VARCHAR, max_power_kw NUMBER(8,2),
  station_status VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE FACT_CHARGING_SESSION (
  session_id VARCHAR PRIMARY KEY, vehicle_id VARCHAR, customer_id VARCHAR, station_id VARCHAR,
  session_date DATE, session_hour NUMBER, start_time TIMESTAMP_NTZ, end_time TIMESTAMP_NTZ,
  charging_duration_minutes NUMBER, energy_consumed_kwh NUMBER(10,2), charging_cost NUMBER(12,2),
  cost_per_kwh NUMBER(10,2), avg_power_kw NUMBER(10,2), session_status VARCHAR, is_peak_hour BOOLEAN,
  _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE FACT_BATTERY_HEALTH (
  battery_record_id VARCHAR PRIMARY KEY, vehicle_id VARCHAR, record_date DATE, battery_health_percentage NUMBER(5,2),
  temperature_celsius NUMBER(6,2), charge_cycles NUMBER, voltage NUMBER(8,2), health_band VARCHAR,
  _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE FACT_ENERGY_CONSUMPTION (
  energy_record_id VARCHAR PRIMARY KEY, station_id VARCHAR, record_date DATE, total_energy_kwh NUMBER(12,2),
  peak_load_kw NUMBER(10,2), load_factor_pct NUMBER(6,2), grid_source VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE PROCEDURE EV_ANALYTICS_DB.GOLD.SP_SILVER_TO_GOLD()
RETURNS VARCHAR
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
PACKAGES = ('snowflake-snowpark-python')
HANDLER = 'run'
EXECUTE AS CALLER
AS
$$
from datetime import datetime

DB = "EV_ANALYTICS_DB"
SRC = "METADATA$ACTION = 'INSERT' AND is_valid"

MERGES = {
    "DIM_CUSTOMER": f"""
        MERGE INTO {DB}.GOLD.DIM_CUSTOMER t USING (
          SELECT customer_id, customer_name, city, state, signup_date, customer_segment, tenure_days
          FROM {DB}.SILVER.STR_SLV_CUSTOMERS WHERE {SRC}) s
        ON t.customer_id = s.customer_id
        WHEN MATCHED THEN UPDATE SET customer_name=s.customer_name, city=s.city, state=s.state,
             signup_date=s.signup_date, customer_segment=s.customer_segment, tenure_days=s.tenure_days,
             _updated_at=CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN INSERT VALUES (s.customer_id, s.customer_name, s.city, s.state, s.signup_date,
             s.customer_segment, s.tenure_days, CURRENT_TIMESTAMP())""",
    "DIM_VEHICLE": f"""
        MERGE INTO {DB}.GOLD.DIM_VEHICLE t USING (
          SELECT vehicle_id, customer_id, brand, model, battery_capacity_kwh, manufacturing_year,
                 vehicle_age_years, vehicle_type
          FROM {DB}.SILVER.STR_SLV_VEHICLES WHERE {SRC}) s
        ON t.vehicle_id = s.vehicle_id
        WHEN MATCHED THEN UPDATE SET customer_id=s.customer_id, brand=s.brand, model=s.model,
             battery_capacity_kwh=s.battery_capacity_kwh, manufacturing_year=s.manufacturing_year,
             vehicle_age_years=s.vehicle_age_years, vehicle_type=s.vehicle_type, _updated_at=CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN INSERT VALUES (s.vehicle_id, s.customer_id, s.brand, s.model, s.battery_capacity_kwh,
             s.manufacturing_year, s.vehicle_age_years, s.vehicle_type, CURRENT_TIMESTAMP())""",
    "DIM_STATION": f"""
        MERGE INTO {DB}.GOLD.DIM_STATION t USING (
          SELECT station_id, station_name, city, charger_type, max_power_kw, station_status
          FROM {DB}.SILVER.STR_SLV_CHARGING_STATIONS WHERE {SRC}) s
        ON t.station_id = s.station_id
        WHEN MATCHED THEN UPDATE SET station_name=s.station_name, city=s.city, charger_type=s.charger_type,
             max_power_kw=s.max_power_kw, station_status=s.station_status, _updated_at=CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN INSERT VALUES (s.station_id, s.station_name, s.city, s.charger_type, s.max_power_kw,
             s.station_status, CURRENT_TIMESTAMP())""",
    "FACT_CHARGING_SESSION": f"""
        MERGE INTO {DB}.GOLD.FACT_CHARGING_SESSION t USING (
          SELECT c.session_id, c.vehicle_id, COALESCE(v.customer_id, 'UNKNOWN') customer_id, c.station_id,
                 c.session_date, c.session_hour, c.start_time, c.end_time, c.charging_duration_minutes,
                 c.energy_consumed_kwh, c.charging_cost, c.cost_per_kwh, c.avg_power_kw, c.session_status,
                 c.session_hour BETWEEN 17 AND 21 is_peak_hour
          FROM {DB}.SILVER.STR_SLV_CHARGING_SESSIONS c
          LEFT JOIN {DB}.SILVER.VEHICLES v ON c.vehicle_id = v.vehicle_id
          WHERE c.METADATA$ACTION = 'INSERT' AND c.is_valid) s
        ON t.session_id = s.session_id
        WHEN MATCHED THEN UPDATE SET vehicle_id=s.vehicle_id, customer_id=s.customer_id, station_id=s.station_id,
             session_date=s.session_date, session_hour=s.session_hour, start_time=s.start_time, end_time=s.end_time,
             charging_duration_minutes=s.charging_duration_minutes, energy_consumed_kwh=s.energy_consumed_kwh,
             charging_cost=s.charging_cost, cost_per_kwh=s.cost_per_kwh, avg_power_kw=s.avg_power_kw,
             session_status=s.session_status, is_peak_hour=s.is_peak_hour, _updated_at=CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN INSERT VALUES (s.session_id, s.vehicle_id, s.customer_id, s.station_id,
             s.session_date, s.session_hour, s.start_time, s.end_time, s.charging_duration_minutes,
             s.energy_consumed_kwh, s.charging_cost, s.cost_per_kwh, s.avg_power_kw, s.session_status,
             s.is_peak_hour, CURRENT_TIMESTAMP())""",
    "FACT_BATTERY_HEALTH": f"""
        MERGE INTO {DB}.GOLD.FACT_BATTERY_HEALTH t USING (
          SELECT battery_record_id, vehicle_id, record_date, battery_health_percentage, temperature_celsius,
                 charge_cycles, voltage, health_band
          FROM {DB}.SILVER.STR_SLV_BATTERY_HEALTH WHERE {SRC}) s
        ON t.battery_record_id = s.battery_record_id
        WHEN MATCHED THEN UPDATE SET vehicle_id=s.vehicle_id, record_date=s.record_date,
             battery_health_percentage=s.battery_health_percentage, temperature_celsius=s.temperature_celsius,
             charge_cycles=s.charge_cycles, voltage=s.voltage, health_band=s.health_band,
             _updated_at=CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN INSERT VALUES (s.battery_record_id, s.vehicle_id, s.record_date,
             s.battery_health_percentage, s.temperature_celsius, s.charge_cycles, s.voltage, s.health_band,
             CURRENT_TIMESTAMP())""",
    "FACT_ENERGY_CONSUMPTION": f"""
        MERGE INTO {DB}.GOLD.FACT_ENERGY_CONSUMPTION t USING (
          SELECT energy_record_id, station_id, record_date, total_energy_kwh, peak_load_kw,
                 IFF(peak_load_kw > 0, ROUND(total_energy_kwh / (peak_load_kw * 24) * 100, 2), 0) load_factor_pct,
                 grid_source
          FROM {DB}.SILVER.STR_SLV_ENERGY_CONSUMPTION WHERE {SRC}) s
        ON t.energy_record_id = s.energy_record_id
        WHEN MATCHED THEN UPDATE SET station_id=s.station_id, record_date=s.record_date,
             total_energy_kwh=s.total_energy_kwh, peak_load_kw=s.peak_load_kw, load_factor_pct=s.load_factor_pct,
             grid_source=s.grid_source, _updated_at=CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN INSERT VALUES (s.energy_record_id, s.station_id, s.record_date, s.total_energy_kwh,
             s.peak_load_kw, s.load_factor_pct, s.grid_source, CURRENT_TIMESTAMP())""",
}

def log(session, entity, ins, upd, status, err, start):
    session.sql(
        f"INSERT INTO {DB}.AUDIT.PROCESS_LOG (process_name, layer, entity, rows_inserted, rows_updated, "
        "status, error_message, start_ts) VALUES ('SP_SILVER_TO_GOLD', 'GOLD', ?, ?, ?, ?, ?, ?)",
        params=[entity, ins, upd, status, err, start],
    ).collect()

def run(session):
    results, failed = [], []
    for entity, sql in MERGES.items():
        start = datetime.now()
        try:
            row = session.sql(sql).collect()[0]
            ins, upd = int(row[0]), int(row[1])
            log(session, entity, ins, upd, "SUCCESS", None, start)
            results.append(f"{entity}: +{ins}/~{upd}")
        except Exception as e:
            log(session, entity, 0, 0, "FAILED", str(e)[:4000], start)
            failed.append(entity)
    return ("FAILED: " + ",".join(failed) + " | " if failed else "SILVER -> GOLD completed | ") + "; ".join(results)
$$;

DROP VIEW IF EXISTS VW_KPI_SUMMARY;
DROP VIEW IF EXISTS VW_DAILY_CHARGING_TREND;
DROP VIEW IF EXISTS VW_STATION_PERFORMANCE;
DROP VIEW IF EXISTS VW_HOURLY_DEMAND;
DROP VIEW IF EXISTS VW_CITY_PERFORMANCE;
DROP VIEW IF EXISTS VW_BATTERY_DEGRADATION;
DROP VIEW IF EXISTS VW_MONTHLY_BATTERY_TREND;
DROP VIEW IF EXISTS VW_STATION_ENERGY;
DROP VIEW IF EXISTS VW_GRID_SOURCE_MIX;
DROP VIEW IF EXISTS VW_SEGMENT_SUMMARY;
DROP VIEW IF EXISTS VW_CUSTOMER_LIFETIME_VALUE;
