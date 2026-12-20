USE ROLE ACCOUNTADMIN;
USE WAREHOUSE EV_WH;
USE SCHEMA EV_ANALYTICS_DB.SILVER;

CREATE OR REPLACE TABLE CUSTOMERS (
  customer_id VARCHAR PRIMARY KEY, customer_name VARCHAR, city VARCHAR, state VARCHAR, signup_date DATE,
  customer_segment VARCHAR, tenure_days NUMBER, is_valid BOOLEAN, _source_file VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE VEHICLES (
  vehicle_id VARCHAR PRIMARY KEY, customer_id VARCHAR, brand VARCHAR, model VARCHAR, battery_capacity_kwh NUMBER(8,2),
  manufacturing_year NUMBER(4), vehicle_age_years NUMBER, vehicle_type VARCHAR,
  is_valid BOOLEAN, _source_file VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE CHARGING_STATIONS (
  station_id VARCHAR PRIMARY KEY, station_name VARCHAR, city VARCHAR, charger_type VARCHAR, max_power_kw NUMBER(8,2),
  station_status VARCHAR, is_valid BOOLEAN, _source_file VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE CHARGING_SESSIONS (
  session_id VARCHAR PRIMARY KEY, vehicle_id VARCHAR, station_id VARCHAR, start_time TIMESTAMP_NTZ,
  end_time TIMESTAMP_NTZ, energy_consumed_kwh NUMBER(10,2), charging_duration_minutes NUMBER,
  charging_cost NUMBER(12,2), session_status VARCHAR, cost_per_kwh NUMBER(10,2), avg_power_kw NUMBER(10,2),
  session_date DATE, session_hour NUMBER(2), is_valid BOOLEAN, _source_file VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE BATTERY_HEALTH (
  battery_record_id VARCHAR PRIMARY KEY, vehicle_id VARCHAR, record_date DATE, battery_health_percentage NUMBER(5,2),
  temperature_celsius NUMBER(6,2), charge_cycles NUMBER, voltage NUMBER(8,2), health_band VARCHAR,
  is_valid BOOLEAN, _source_file VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE TABLE ENERGY_CONSUMPTION (
  energy_record_id VARCHAR PRIMARY KEY, station_id VARCHAR, record_date DATE, total_energy_kwh NUMBER(12,2),
  peak_load_kw NUMBER(10,2), grid_source VARCHAR, is_valid BOOLEAN, _source_file VARCHAR, _updated_at TIMESTAMP_LTZ);

CREATE OR REPLACE PROCEDURE EV_ANALYTICS_DB.SILVER.SP_BRONZE_TO_SILVER()
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
  st TIMESTAMP_LTZ;
  ent VARCHAR;
  msg VARCHAR DEFAULT '';
BEGIN
  ent := 'CUSTOMERS'; st := CURRENT_TIMESTAMP();
  MERGE INTO EV_ANALYTICS_DB.SILVER.CUSTOMERS t USING (
    SELECT UPPER(TRIM(customer_id)) customer_id,
           COALESCE(TRIM(customer_name), 'Unknown') customer_name,
           COALESCE(INITCAP(TRIM(city)), 'Unknown') city,
           COALESCE(INITCAP(TRIM(state)), 'Unknown') state,
           COALESCE(TRY_TO_DATE(signup_date), '1900-01-01'::DATE) signup_date,
           COALESCE(NULLIF(INITCAP(TRIM(customer_segment)), ''), 'Standard') customer_segment,
           IFF(TRY_TO_DATE(signup_date) IS NULL, NULL, DATEDIFF('day', TRY_TO_DATE(signup_date), CURRENT_DATE())) tenure_days,
           (customer_id IS NOT NULL AND customer_name IS NOT NULL AND TRY_TO_DATE(signup_date) IS NOT NULL) is_valid,
           _file_name
    FROM EV_ANALYTICS_DB.BRONZE.STR_RAW_CUSTOMERS
    WHERE customer_id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(customer_id)) ORDER BY _load_ts DESC, _file_row_number DESC) = 1
  ) s ON t.customer_id = s.customer_id
  WHEN MATCHED THEN UPDATE SET customer_name=s.customer_name, city=s.city, state=s.state, signup_date=s.signup_date,
       customer_segment=s.customer_segment, tenure_days=s.tenure_days, is_valid=s.is_valid,
       _source_file=s._file_name, _updated_at=CURRENT_TIMESTAMP()
  WHEN NOT MATCHED THEN INSERT VALUES (s.customer_id, s.customer_name, s.city, s.state, s.signup_date,
       s.customer_segment, s.tenure_days, s.is_valid, s._file_name, CURRENT_TIMESTAMP());
  INSERT INTO EV_ANALYTICS_DB.AUDIT.PROCESS_LOG (process_name, layer, entity, rows_inserted, status, start_ts)
    VALUES ('SP_BRONZE_TO_SILVER', 'SILVER', :ent, :SQLROWCOUNT, 'SUCCESS', :st);

  ent := 'VEHICLES'; st := CURRENT_TIMESTAMP();
  MERGE INTO EV_ANALYTICS_DB.SILVER.VEHICLES t USING (
    SELECT UPPER(TRIM(vehicle_id)) vehicle_id,
           COALESCE(UPPER(TRIM(customer_id)), 'UNKNOWN') customer_id,
           COALESCE(TRIM(brand), 'Unknown') brand,
           COALESCE(TRIM(model), 'Unknown') model,
           COALESCE(TRY_TO_DECIMAL(battery_capacity_kwh, 8, 2), 0) battery_capacity_kwh,
           COALESCE(TRY_TO_NUMBER(manufacturing_year), YEAR(CURRENT_DATE())) manufacturing_year,
           GREATEST(YEAR(CURRENT_DATE()) - COALESCE(TRY_TO_NUMBER(manufacturing_year), YEAR(CURRENT_DATE())), 0) vehicle_age_years,
           COALESCE(INITCAP(TRIM(vehicle_type)), 'Unknown') vehicle_type,
           (vehicle_id IS NOT NULL AND customer_id IS NOT NULL AND TRY_TO_DECIMAL(battery_capacity_kwh, 8, 2) > 0) is_valid,
           _file_name
    FROM EV_ANALYTICS_DB.BRONZE.STR_RAW_VEHICLES
    WHERE vehicle_id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(vehicle_id)) ORDER BY _load_ts DESC, _file_row_number DESC) = 1
  ) s ON t.vehicle_id = s.vehicle_id
  WHEN MATCHED THEN UPDATE SET customer_id=s.customer_id, brand=s.brand, model=s.model,
       battery_capacity_kwh=s.battery_capacity_kwh, manufacturing_year=s.manufacturing_year,
       vehicle_age_years=s.vehicle_age_years, vehicle_type=s.vehicle_type, is_valid=s.is_valid,
       _source_file=s._file_name, _updated_at=CURRENT_TIMESTAMP()
  WHEN NOT MATCHED THEN INSERT VALUES (s.vehicle_id, s.customer_id, s.brand, s.model, s.battery_capacity_kwh,
       s.manufacturing_year, s.vehicle_age_years, s.vehicle_type, s.is_valid, s._file_name, CURRENT_TIMESTAMP());
  INSERT INTO EV_ANALYTICS_DB.AUDIT.PROCESS_LOG (process_name, layer, entity, rows_inserted, status, start_ts)
    VALUES ('SP_BRONZE_TO_SILVER', 'SILVER', :ent, :SQLROWCOUNT, 'SUCCESS', :st);

  ent := 'CHARGING_STATIONS'; st := CURRENT_TIMESTAMP();
  MERGE INTO EV_ANALYTICS_DB.SILVER.CHARGING_STATIONS t USING (
    SELECT UPPER(TRIM(station_id)) station_id,
           COALESCE(TRIM(station_name), 'Unnamed Station') station_name,
           COALESCE(INITCAP(TRIM(city)), 'Unknown') city,
           COALESCE(INITCAP(TRIM(charger_type)), 'Unknown') charger_type,
           COALESCE(TRY_TO_DECIMAL(max_power_kw, 8, 2), 0) max_power_kw,
           COALESCE(INITCAP(TRIM(station_status)), 'Unknown') station_status,
           (station_id IS NOT NULL AND TRY_TO_DECIMAL(max_power_kw, 8, 2) IS NOT NULL) is_valid,
           _file_name
    FROM EV_ANALYTICS_DB.BRONZE.STR_RAW_CHARGING_STATIONS
    WHERE station_id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(station_id)) ORDER BY _load_ts DESC, _file_row_number DESC) = 1
  ) s ON t.station_id = s.station_id
  WHEN MATCHED THEN UPDATE SET station_name=s.station_name, city=s.city, charger_type=s.charger_type,
       max_power_kw=s.max_power_kw, station_status=s.station_status, is_valid=s.is_valid,
       _source_file=s._file_name, _updated_at=CURRENT_TIMESTAMP()
  WHEN NOT MATCHED THEN INSERT VALUES (s.station_id, s.station_name, s.city, s.charger_type, s.max_power_kw,
       s.station_status, s.is_valid, s._file_name, CURRENT_TIMESTAMP());
  INSERT INTO EV_ANALYTICS_DB.AUDIT.PROCESS_LOG (process_name, layer, entity, rows_inserted, status, start_ts)
    VALUES ('SP_BRONZE_TO_SILVER', 'SILVER', :ent, :SQLROWCOUNT, 'SUCCESS', :st);

  ent := 'CHARGING_SESSIONS'; st := CURRENT_TIMESTAMP();
  MERGE INTO EV_ANALYTICS_DB.SILVER.CHARGING_SESSIONS t USING (
    SELECT session_id, vehicle_id, station_id, start_time, end_time, energy_consumed_kwh, charging_duration_minutes,
           charging_cost, session_status,
           IFF(energy_consumed_kwh > 0, ROUND(charging_cost / energy_consumed_kwh, 2), 0) cost_per_kwh,
           IFF(charging_duration_minutes > 0, ROUND(energy_consumed_kwh / (charging_duration_minutes / 60), 2), 0) avg_power_kw,
           start_time::DATE session_date, HOUR(start_time) session_hour, is_valid, _file_name
    FROM (
      SELECT UPPER(TRIM(session_id)) session_id,
             COALESCE(UPPER(TRIM(vehicle_id)), 'UNKNOWN') vehicle_id,
             COALESCE(UPPER(TRIM(station_id)), 'UNKNOWN') station_id,
             TRY_TO_TIMESTAMP_NTZ(start_time) start_time,
             COALESCE(TRY_TO_TIMESTAMP_NTZ(end_time),
                      DATEADD('minute', COALESCE(TRY_TO_NUMBER(charging_duration_minutes), 0), TRY_TO_TIMESTAMP_NTZ(start_time))) end_time,
             COALESCE(TRY_TO_DECIMAL(energy_consumed_kwh, 10, 2), 0) energy_consumed_kwh,
             COALESCE(TRY_TO_NUMBER(charging_duration_minutes),
                      DATEDIFF('minute', TRY_TO_TIMESTAMP_NTZ(start_time), TRY_TO_TIMESTAMP_NTZ(end_time)), 0) charging_duration_minutes,
             COALESCE(TRY_TO_DECIMAL(charging_cost, 12, 2), 0) charging_cost,
             COALESCE(INITCAP(TRIM(session_status)), 'Unknown') session_status,
             (session_id IS NOT NULL AND vehicle_id IS NOT NULL AND station_id IS NOT NULL
              AND TRY_TO_TIMESTAMP_NTZ(start_time) IS NOT NULL AND TRY_TO_DECIMAL(energy_consumed_kwh, 10, 2) IS NOT NULL) is_valid,
             _file_name
      FROM EV_ANALYTICS_DB.BRONZE.STR_RAW_CHARGING_SESSIONS
      WHERE session_id IS NOT NULL AND TRY_TO_TIMESTAMP_NTZ(start_time) IS NOT NULL
      QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(session_id)) ORDER BY _load_ts DESC, _file_row_number DESC) = 1)
  ) s ON t.session_id = s.session_id
  WHEN MATCHED THEN UPDATE SET vehicle_id=s.vehicle_id, station_id=s.station_id, start_time=s.start_time,
       end_time=s.end_time, energy_consumed_kwh=s.energy_consumed_kwh, charging_duration_minutes=s.charging_duration_minutes,
       charging_cost=s.charging_cost, session_status=s.session_status, cost_per_kwh=s.cost_per_kwh,
       avg_power_kw=s.avg_power_kw, session_date=s.session_date, session_hour=s.session_hour, is_valid=s.is_valid,
       _source_file=s._file_name, _updated_at=CURRENT_TIMESTAMP()
  WHEN NOT MATCHED THEN INSERT VALUES (s.session_id, s.vehicle_id, s.station_id, s.start_time, s.end_time,
       s.energy_consumed_kwh, s.charging_duration_minutes, s.charging_cost, s.session_status, s.cost_per_kwh,
       s.avg_power_kw, s.session_date, s.session_hour, s.is_valid, s._file_name, CURRENT_TIMESTAMP());
  INSERT INTO EV_ANALYTICS_DB.AUDIT.PROCESS_LOG (process_name, layer, entity, rows_inserted, status, start_ts)
    VALUES ('SP_BRONZE_TO_SILVER', 'SILVER', :ent, :SQLROWCOUNT, 'SUCCESS', :st);

  ent := 'BATTERY_HEALTH'; st := CURRENT_TIMESTAMP();
  MERGE INTO EV_ANALYTICS_DB.SILVER.BATTERY_HEALTH t USING (
    SELECT battery_record_id, vehicle_id, record_date, soh battery_health_percentage, temperature_celsius,
           charge_cycles, voltage,
           CASE WHEN soh >= 90 THEN 'Excellent' WHEN soh >= 80 THEN 'Good' WHEN soh >= 70 THEN 'Fair' ELSE 'Poor' END health_band,
           is_valid, _file_name
    FROM (
      SELECT UPPER(TRIM(battery_record_id)) battery_record_id,
             COALESCE(UPPER(TRIM(vehicle_id)), 'UNKNOWN') vehicle_id,
             COALESCE(TRY_TO_DATE(record_date), '1900-01-01'::DATE) record_date,
             COALESCE(TRY_TO_DECIMAL(battery_health_percentage, 5, 2), 0) soh,
             COALESCE(TRY_TO_DECIMAL(temperature_celsius, 6, 2), 25) temperature_celsius,
             COALESCE(TRY_TO_NUMBER(charge_cycles), 0) charge_cycles,
             COALESCE(TRY_TO_DECIMAL(voltage, 8, 2), 0) voltage,
             (battery_record_id IS NOT NULL AND vehicle_id IS NOT NULL
              AND TRY_TO_DECIMAL(battery_health_percentage, 5, 2) BETWEEN 0 AND 100) is_valid,
             _file_name
      FROM EV_ANALYTICS_DB.BRONZE.STR_RAW_BATTERY_HEALTH
      WHERE battery_record_id IS NOT NULL
      QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(battery_record_id)) ORDER BY _load_ts DESC, _file_row_number DESC) = 1)
  ) s ON t.battery_record_id = s.battery_record_id
  WHEN MATCHED THEN UPDATE SET vehicle_id=s.vehicle_id, record_date=s.record_date,
       battery_health_percentage=s.battery_health_percentage, temperature_celsius=s.temperature_celsius,
       charge_cycles=s.charge_cycles, voltage=s.voltage, health_band=s.health_band, is_valid=s.is_valid,
       _source_file=s._file_name, _updated_at=CURRENT_TIMESTAMP()
  WHEN NOT MATCHED THEN INSERT VALUES (s.battery_record_id, s.vehicle_id, s.record_date, s.battery_health_percentage,
       s.temperature_celsius, s.charge_cycles, s.voltage, s.health_band, s.is_valid, s._file_name, CURRENT_TIMESTAMP());
  INSERT INTO EV_ANALYTICS_DB.AUDIT.PROCESS_LOG (process_name, layer, entity, rows_inserted, status, start_ts)
    VALUES ('SP_BRONZE_TO_SILVER', 'SILVER', :ent, :SQLROWCOUNT, 'SUCCESS', :st);

  ent := 'ENERGY_CONSUMPTION'; st := CURRENT_TIMESTAMP();
  MERGE INTO EV_ANALYTICS_DB.SILVER.ENERGY_CONSUMPTION t USING (
    SELECT UPPER(TRIM(energy_record_id)) energy_record_id,
           COALESCE(UPPER(TRIM(station_id)), 'UNKNOWN') station_id,
           COALESCE(TRY_TO_DATE(record_date), '1900-01-01'::DATE) record_date,
           COALESCE(TRY_TO_DECIMAL(total_energy_kwh, 12, 2), 0) total_energy_kwh,
           COALESCE(TRY_TO_DECIMAL(peak_load_kw, 10, 2), 0) peak_load_kw,
           COALESCE(INITCAP(TRIM(grid_source)), 'Unknown') grid_source,
           (energy_record_id IS NOT NULL AND station_id IS NOT NULL AND TRY_TO_DECIMAL(total_energy_kwh, 12, 2) IS NOT NULL) is_valid,
           _file_name
    FROM EV_ANALYTICS_DB.BRONZE.STR_RAW_ENERGY_CONSUMPTION
    WHERE energy_record_id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(energy_record_id)) ORDER BY _load_ts DESC, _file_row_number DESC) = 1
  ) s ON t.energy_record_id = s.energy_record_id
  WHEN MATCHED THEN UPDATE SET station_id=s.station_id, record_date=s.record_date, total_energy_kwh=s.total_energy_kwh,
       peak_load_kw=s.peak_load_kw, grid_source=s.grid_source, is_valid=s.is_valid,
       _source_file=s._file_name, _updated_at=CURRENT_TIMESTAMP()
  WHEN NOT MATCHED THEN INSERT VALUES (s.energy_record_id, s.station_id, s.record_date, s.total_energy_kwh,
       s.peak_load_kw, s.grid_source, s.is_valid, s._file_name, CURRENT_TIMESTAMP());
  INSERT INTO EV_ANALYTICS_DB.AUDIT.PROCESS_LOG (process_name, layer, entity, rows_inserted, status, start_ts)
    VALUES ('SP_BRONZE_TO_SILVER', 'SILVER', :ent, :SQLROWCOUNT, 'SUCCESS', :st);

  RETURN 'BRONZE -> SILVER completed';
EXCEPTION
  WHEN OTHER THEN
    msg := SQLERRM;
    INSERT INTO EV_ANALYTICS_DB.AUDIT.PROCESS_LOG (process_name, layer, entity, status, error_message, start_ts)
      VALUES ('SP_BRONZE_TO_SILVER', 'SILVER', :ent, 'FAILED', :msg, :st);
    RETURN 'FAILED at ' || ent || ': ' || msg;
END;
$$;

CREATE OR REPLACE STREAM STR_SLV_CUSTOMERS          ON TABLE CUSTOMERS;
CREATE OR REPLACE STREAM STR_SLV_VEHICLES           ON TABLE VEHICLES;
CREATE OR REPLACE STREAM STR_SLV_CHARGING_STATIONS  ON TABLE CHARGING_STATIONS;
CREATE OR REPLACE STREAM STR_SLV_CHARGING_SESSIONS  ON TABLE CHARGING_SESSIONS;
CREATE OR REPLACE STREAM STR_SLV_BATTERY_HEALTH     ON TABLE BATTERY_HEALTH;
CREATE OR REPLACE STREAM STR_SLV_ENERGY_CONSUMPTION ON TABLE ENERGY_CONSUMPTION;
