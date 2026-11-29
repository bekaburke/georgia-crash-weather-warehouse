-- ================================================================
-- Georgia Crash Data Warehouse - CONSOLIDATED SCHEMA/LOAD DRAFT
-- STATUS: INCOMPLETE; DO NOT EXECUTE ON EXISTING LIVE DATABASE.
-- Reconstructed enrichment verified against all 1,895,149 animal flags.
-- Crash fact DDL dependency ordering corrected; NOAA raw import and load orchestration still missing.
-- Source-backed crash schema/dimensions/loader + live NOAA DDL.
-- DOES NOT YET reproduce the finished 1,895,149-row warehouse.
-- Missing original NOAA FILE IMPORT and verified unit transformations; clean-load matching controller, and complete
-- crash time/animal enrichment controller, plus clean-instance test.
-- Hard-coded crashes_prepared.tsv path is commented out.
-- ================================================================


-- ====================================================================
-- 01 DATABASE AND STAGING - ORIGINAL
-- ====================================================================

CREATE DATABASE IF NOT EXISTS ga_crash_dw;

USE ga_crash_dw;

CREATE TABLE IF NOT EXISTS stg_crashes (
    source_row_id BIGINT AUTO_INCREMENT PRIMARY KEY,
    serious_injuries VARCHAR(50),
    visible_injuries VARCHAR(50),
    agency_name VARCHAR(255),
    crash_date VARCHAR(50),
    intersection_name TEXT,
    kabco_severity VARCHAR(100),
    light_conditions VARCHAR(150),
    location_at_impact VARCHAR(150),
    manner_of_collision VARCHAR(200),
    roadway TEXT,
    surface_condition VARCHAR(100),
    crash_time VARCHAR(50),
    safety_equipment TEXT,
    weather_condition VARCHAR(150),
    fatalities VARCHAR(50),
    latitude VARCHAR(50),
    longitude VARCHAR(50),
    city VARCHAR(150),
    county VARCHAR(150),
    first_harmful_event TEXT,
    contributing_factor TEXT,
    most_harmful_event TEXT
);


-- ====================================================================
-- 02 STAGING LOAD - COMMENTED: REQUIRES ORIGINAL TSV AND LOCAL PATH
-- ====================================================================


-- NOAA staging import
-- Replace the file path with the actual CSV location.

LOAD DATA LOCAL INFILE
'C:\Users\rccol\Desktop\CompSci\Current Semester\CSCI 7435 - Data Warehousing\Project\Data\noaa_combined.csv'
INTO TABLE stg_noaa
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES
(
    station_id,
    station_name,
    @latitude,
    @longitude,
    @elevation,
    @observation_date,
    awnd,
    prcp,
    tavg,
    tmax,
    tmin
)
SET
    latitude = NULLIF(@latitude, ''),
    longitude = NULLIF(@longitude, ''),
    elevation = NULLIF(@elevation, ''),
    observation_date =
        STR_TO_DATE(@observation_date, '%m/%d/%Y');


-- ====================================================================
-- 03 STAGING VALIDATION - ORIGINAL
-- ====================================================================

USE ga_crash_dw;

-- 1. Total loaded records
SELECT COUNT(*) AS total_rows
FROM stg_crashes;

-- 2. Check the identifier range
SELECT
    MIN(source_row_id) AS first_id,
    MAX(source_row_id) AS last_id,
    COUNT(DISTINCT source_row_id) AS unique_ids
FROM stg_crashes;

-- 3. Check date range
SELECT
    MIN(crash_date) AS earliest_date,
    MAX(crash_date) AS latest_date,
    SUM(crash_date IS NULL OR crash_date = '') AS missing_dates
FROM stg_crashes;

-- 4. Look for suspicious dates
SELECT crash_date, COUNT(*) AS records
FROM stg_crashes
WHERE crash_date NOT BETWEEN '2021-01-01' AND '2025-12-31'
   OR crash_date IS NULL
GROUP BY crash_date
LIMIT 20;


-- ====================================================================
-- 04 DIMENSIONS - ORIGINAL
-- ====================================================================

USE ga_crash_dw;

-- ==========================================
-- DIMENSION 1: DATE
-- ==========================================

CREATE TABLE IF NOT EXISTS dim_date (
    date_key INT PRIMARY KEY,
    full_date DATE UNIQUE,
    day_of_month TINYINT,
    month_number TINYINT,
    month_name VARCHAR(20),
    quarter_number TINYINT,
    year_number SMALLINT,
    day_of_week VARCHAR(20)
);

-- Reserved Unknown member
INSERT IGNORE INTO dim_date (
    date_key,
    full_date,
    month_name,
    day_of_week
)
VALUES (
    0,
    NULL,
    'Unknown',
    'Unknown'
);

-- Generate all dates from 2021 through 2025
SET SESSION cte_max_recursion_depth = 2000;

INSERT IGNORE INTO dim_date (
    date_key,
    full_date,
    day_of_month,
    month_number,
    month_name,
    quarter_number,
    year_number,
    day_of_week
)
WITH RECURSIVE dates AS (
    SELECT
        0 AS n,
        DATE('2021-01-01') AS d

    UNION ALL

    SELECT
        n + 1,
        DATE_ADD(d, INTERVAL 1 DAY)
    FROM dates
    WHERE d < '2025-12-31'
)
SELECT
    n + 1,
    d,
    DAY(d),
    MONTH(d),
    MONTHNAME(d),
    QUARTER(d),
    YEAR(d),
    DAYNAME(d)
FROM dates;

-- ==========================================
-- VERIFY DATE DIMENSION
-- ==========================================

SELECT COUNT(*) AS total_dates
FROM dim_date;

SELECT
    MIN(full_date) AS first_date,
    MAX(full_date) AS last_date
FROM dim_date;

SELECT *
FROM dim_date
ORDER BY date_key
LIMIT 10;

-- ==========================================
-- DIMENSION 2: LOCATION
-- ==========================================
-- ==========================================
-- DIMENSION 2: LOCATION
-- ==========================================

USE ga_crash_dw;

-- Rebuild location dimension deterministically
-- Safe now because fact_crash has not been created
DROP TABLE IF EXISTS dim_location;

CREATE TABLE dim_location (
    location_key INT AUTO_INCREMENT PRIMARY KEY,
    location_nk VARCHAR(350) NOT NULL UNIQUE,
    county VARCHAR(150) NOT NULL,
    city VARCHAR(150) NOT NULL,
    state_name VARCHAR(50) NOT NULL DEFAULT 'Georgia',

    INDEX idx_location_county (county),
    INDEX idx_location_city (city)
);

-- Reserve -1 for missing county AND city
INSERT INTO dim_location (
    location_key,
    location_nk,
    county,
    city,
    state_name
)
VALUES (
    -1,
    'UNKNOWN|UNKNOWN',
    'Unknown',
    'Unknown',
    'Georgia'
);

-- Normalize source locations
INSERT INTO dim_location (
    location_nk,
    county,
    city,
    state_name
)
SELECT
    CONCAT(county_clean, '|', city_clean),
    county_clean,
    city_clean,
    'Georgia'
FROM (
    SELECT DISTINCT
        CASE
            WHEN county IS NULL
              OR LOWER(TRIM(county)) IN
                 ('', 'none', 'unknown', 'null', 'nan')
            THEN 'Unknown'
            ELSE
				CASE
					WHEN LOWER(TRIM(county)) = 'dekalb'
					THEN 'DeKalb'
					ELSE TRIM(county)
				END
        END AS county_clean,

        CASE
            WHEN city IS NULL
              OR LOWER(TRIM(city)) IN
                 ('', 'none', 'unknown', 'null', 'nan')
            THEN 'Unknown'
            ELSE TRIM(city)
        END AS city_clean

    FROM stg_crashes
) AS cleaned
WHERE NOT (
    county_clean = 'Unknown'
    AND city_clean = 'Unknown'
)
ORDER BY county_clean, city_clean;

-- ==========================================
-- VERIFY LOCATION DIMENSION
-- ==========================================

SELECT COUNT(*) AS total_locations
FROM dim_location;

SELECT *
FROM dim_location
WHERE location_key = -1;

SELECT DISTINCT county
FROM dim_location
ORDER BY county;


-- ==========================================
-- DIMENSION 3: CONDITIONS
-- ==========================================
DROP TABLE IF EXISTS dim_conditions;
CREATE TABLE IF NOT EXISTS dim_conditions (
    conditions_key INT AUTO_INCREMENT PRIMARY KEY,
    weather_condition VARCHAR(150) NOT NULL,
    light_condition VARCHAR(150) NOT NULL,
    surface_condition VARCHAR(150) NOT NULL,

    UNIQUE KEY uq_conditions (
        weather_condition,
        light_condition,
        surface_condition
    )
);

-- Unknown member
INSERT INTO dim_conditions (
    conditions_key,
    weather_condition,
    light_condition,
    surface_condition
)
VALUES (
    -1,
    'Unknown',
    'Unknown',
    'Unknown'
);

-- Load distinct combinations
-- ==========================================
-- LOAD CONDITIONS DIMENSION
-- ==========================================

INSERT IGNORE INTO dim_conditions (
    weather_condition,
    light_condition,
    surface_condition
)
SELECT DISTINCT
    CASE
        WHEN weather_condition IS NULL
          OR LOWER(TRIM(weather_condition)) IN
             ('', 'none', '(none)', 'unknown', 'null', 'nan')
        THEN 'Unknown'
        ELSE TRIM(weather_condition)
    END AS weather_clean,

    CASE
        WHEN light_conditions IS NULL
          OR LOWER(TRIM(light_conditions)) IN
             ('', 'none', '(none)', 'unknown', 'null', 'nan')
        THEN 'Unknown'
        ELSE TRIM(light_conditions)
    END AS light_clean,

    CASE
        WHEN surface_condition IS NULL
          OR LOWER(TRIM(surface_condition)) IN
             ('', 'none', '(none)', 'unknown', 'null', 'nan')
        THEN 'Unknown'
        ELSE TRIM(surface_condition)
    END AS surface_clean

FROM stg_crashes
HAVING NOT (
    weather_clean = 'Unknown'
    AND light_clean = 'Unknown'
    AND surface_clean = 'Unknown'
)
ORDER BY
    weather_clean,
    light_clean,
    surface_clean;
    
    
    
    
    SELECT COUNT(*) AS total_conditions
FROM dim_conditions;

SELECT *
FROM dim_conditions
WHERE conditions_key = -1;

SELECT *
FROM dim_conditions
ORDER BY conditions_key
LIMIT 15;


-- ==========================================
-- DIMENSION 4: CRASH TYPE
-- ==========================================

DROP TABLE IF EXISTS dim_crash_type;

CREATE TABLE dim_crash_type (
    crash_type_key INT AUTO_INCREMENT PRIMARY KEY,
    kabco_severity VARCHAR(100) NOT NULL,
    manner_of_collision VARCHAR(200) NOT NULL,

    UNIQUE KEY uq_crash_type (
        kabco_severity,
        manner_of_collision
    )
);

-- Reserved Unknown member
INSERT INTO dim_crash_type (
    crash_type_key,
    kabco_severity,
    manner_of_collision
)
VALUES (
    -1,
    'Unknown',
    'Unknown'
);

-- Populate distinct crash classifications
INSERT INTO dim_crash_type (
    kabco_severity,
    manner_of_collision
)
SELECT
    severity_clean,
    collision_clean
FROM (
    SELECT DISTINCT
        CASE
            WHEN kabco_severity IS NULL
              OR LOWER(TRIM(kabco_severity)) IN
                 ('', 'none', '(none)', 'unknown', 'null', 'nan')
            THEN 'Unknown'
            ELSE TRIM(kabco_severity)
        END AS severity_clean,

        CASE
            WHEN manner_of_collision IS NULL
              OR LOWER(TRIM(manner_of_collision)) IN
                 ('', 'none', '(none)', 'unknown', 'null', 'nan')
            THEN 'Unknown'
            ELSE TRIM(manner_of_collision)
        END AS collision_clean

    FROM stg_crashes
) AS cleaned

-- Don't duplicate our reserved Unknown row
WHERE NOT (
    severity_clean = 'Unknown'
    AND collision_clean = 'Unknown'
)

ORDER BY severity_clean, collision_clean;

-- ==========================================
-- VERIFY CRASH TYPE DIMENSION
-- ==========================================

SELECT COUNT(*) AS total_crash_types
FROM dim_crash_type;

SELECT *
FROM dim_crash_type
WHERE crash_type_key = -1;

SELECT *
FROM dim_crash_type
ORDER BY crash_type_key
LIMIT 15;

-- Check for unnormalized missing values
SELECT COUNT(*) AS remaining_none_values
FROM dim_crash_type
WHERE LOWER(kabco_severity) IN ('none', '(none)')
   OR LOWER(manner_of_collision) IN ('none', '(none)');


-- ====================================================================
-- 05 NOAA TABLE STRUCTURES: REORDERED BEFORE CRASH FACT
-- ====================================================================
-- Source: SHOW CREATE TABLE exports provided November 25, 2026.
-- Note: AUTO_INCREMENT next-value metadata removed for portable rebuild.
-- WARNING: DDL only. stg_noaa data loading and transformation ETL missing.
-- Run on a DISPOSABLE empty database only; do not execute full draft in live DW.

USE ga_crash_dw;

CREATE TABLE IF NOT EXISTS `stg_noaa` (
  `station_id` varchar(30) DEFAULT NULL,
  `station_name` varchar(255) DEFAULT NULL,
  `latitude` decimal(13,10) DEFAULT NULL,
  `longitude` decimal(13,10) DEFAULT NULL,
  `elevation` decimal(10,2) DEFAULT NULL,
  `observation_date` date DEFAULT NULL,
  `awnd` varchar(50) DEFAULT NULL,
  `prcp` varchar(50) DEFAULT NULL,
  `tavg` varchar(50) DEFAULT NULL,
  `tmax` varchar(50) DEFAULT NULL,
  `tmin` varchar(50) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `dim_weather_station` (
  `weather_station_key` int NOT NULL AUTO_INCREMENT,
  `station_id` varchar(30) NOT NULL,
  `station_name` varchar(255) DEFAULT NULL,
  `latitude` decimal(13,10) DEFAULT NULL,
  `longitude` decimal(13,10) DEFAULT NULL,
  `elevation` decimal(10,2) DEFAULT NULL,
  PRIMARY KEY (`weather_station_key`),
  UNIQUE KEY `station_id` (`station_id`),
  KEY `idx_station_location` (`latitude`,`longitude`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;


CREATE TABLE IF NOT EXISTS `fact_daily_weather` (
  `weather_key` bigint NOT NULL AUTO_INCREMENT,
  `weather_station_key` int NOT NULL,
  `date_key` int NOT NULL,
  `precipitation` decimal(10,2) DEFAULT NULL,
  `avg_temperature` decimal(10,2) DEFAULT NULL,
  `max_temperature` decimal(10,2) DEFAULT NULL,
  `min_temperature` decimal(10,2) DEFAULT NULL,
  `avg_wind_speed` decimal(10,2) DEFAULT NULL,
  PRIMARY KEY (`weather_key`),
  UNIQUE KEY `uq_station_date` (`weather_station_key`,`date_key`),
  KEY `idx_weather_date` (`date_key`),
  CONSTRAINT `fk_weather_date` FOREIGN KEY (`date_key`) REFERENCES `dim_date` (`date_key`),
  CONSTRAINT `fk_weather_station` FOREIGN KEY (`weather_station_key`) REFERENCES `dim_weather_station` (`weather_station_key`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;


CREATE TABLE IF NOT EXISTS `weather_station_coverage` (
  `weather_station_key` int NOT NULL,
  `precipitation_days` int NOT NULL,
  `coverage_percent` decimal(5,2) NOT NULL,
  PRIMARY KEY (`weather_station_key`),
  CONSTRAINT `fk_coverage_station` FOREIGN KEY (`weather_station_key`) REFERENCES `dim_weather_station` (`weather_station_key`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;


-- ====================================================================
-- 06 FACT_CRASH: EXACT LIVE COLUMN AND KEY STRUCTURE
-- Depends on dim_date, dim_location, dim_conditions, dim_crash_type,
-- and dim_weather_station (created above).
-- ====================================================================

USE ga_crash_dw;

CREATE TABLE `fact_crash` (
  `crash_key` bigint NOT NULL AUTO_INCREMENT,
  `source_row_id` bigint NOT NULL,
  `date_key` int NOT NULL,
  `location_key` int NOT NULL,
  `conditions_key` int NOT NULL,
  `crash_type_key` int NOT NULL,
  `crash_count` int NOT NULL DEFAULT '1',
  `serious_injuries` int DEFAULT NULL,
  `visible_injuries` int DEFAULT NULL,
  `fatalities` int DEFAULT NULL,
  `crash_time` time DEFAULT NULL,
  `weather_station_key` int DEFAULT NULL,
  `station_distance_km` decimal(8,2) DEFAULT NULL,
  `animal_involved` tinyint(1) DEFAULT NULL,
  PRIMARY KEY (`crash_key`),
  UNIQUE KEY `source_row_id` (`source_row_id`),
  KEY `idx_fact_date` (`date_key`),
  KEY `idx_fact_location` (`location_key`),
  KEY `idx_fact_conditions` (`conditions_key`),
  KEY `idx_fact_crash_type` (`crash_type_key`),
  KEY `idx_crash_weather_station` (`weather_station_key`),
  CONSTRAINT `fk_crash_conditions` FOREIGN KEY (`conditions_key`) REFERENCES `dim_conditions` (`conditions_key`),
  CONSTRAINT `fk_crash_date` FOREIGN KEY (`date_key`) REFERENCES `dim_date` (`date_key`),
  CONSTRAINT `fk_crash_location` FOREIGN KEY (`location_key`) REFERENCES `dim_location` (`location_key`),
  CONSTRAINT `fk_crash_type` FOREIGN KEY (`crash_type_key`) REFERENCES `dim_crash_type` (`crash_type_key`),
  CONSTRAINT `fk_crash_weather_station` FOREIGN KEY (`weather_station_key`) REFERENCES `dim_weather_station` (`weather_station_key`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ====================================================================
-- 06 FACT LOAD CHECKPOINTS
-- ====================================================================

USE ga_crash_dw;
CREATE TABLE IF NOT EXISTS etl_batch_progress (
    process_name VARCHAR(50) PRIMARY KEY,
    last_completed_id BIGINT NOT NULL DEFAULT 0
);
INSERT INTO etl_batch_progress (process_name,last_completed_id)
VALUES ('fact_crash',0)
ON DUPLICATE KEY UPDATE last_completed_id=last_completed_id;

-- After staging and dimensions are populated on a fresh build:
-- CALL load_fact_batches(10);
-- Repeat until source-to-fact counts match; do not rerun on the live DB.


-- ====================================================================
-- 07 RESTARTABLE FACT LOADER - SELECTED FINAL VERSION
-- ====================================================================

USE ga_crash_dw;

-- ==========================================
-- AUTOMATED FACT TABLE BATCH LOADER
-- ==========================================

DROP PROCEDURE IF EXISTS load_fact_batches;

DELIMITER $$

CREATE PROCEDURE load_fact_batches(
    IN p_max_batches INT
)
BEGIN
    DECLARE v_start BIGINT;
    DECLARE v_end BIGINT;
    DECLARE v_max BIGINT;
    DECLARE v_batch_size INT DEFAULT 1000;
    DECLARE v_batches_done INT DEFAULT 0;

    -- Roll back the current batch if an error occurs
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- Resume after the last completed batch
    SELECT last_completed_id + 1
    INTO v_start
    FROM etl_batch_progress
    WHERE process_name = 'fact_crash';

    -- Determine the end of the source data
    SELECT MAX(source_row_id)
    INTO v_max
    FROM stg_crashes;

    WHILE v_start <= v_max
      AND v_batches_done < p_max_batches DO

        SET v_end = LEAST(
            v_start + v_batch_size - 1,
            v_max
        );

        START TRANSACTION;

        INSERT INTO fact_crash (
            source_row_id,
            date_key,
            location_key,
            conditions_key,
            crash_type_key,
            crash_count,
            serious_injuries,
            visible_injuries,
            fatalities
        )
        SELECT
            s.source_row_id,
            COALESCE(d.date_key, 0),
            COALESCE(l.location_key, -1),
            COALESCE(c.conditions_key, -1),
            COALESCE(t.crash_type_key, -1),
            1,

            CASE
                WHEN s.serious_injuries IS NULL
                  OR LOWER(TRIM(s.serious_injuries))
                     IN ('', 'none', 'nan', '(none)')
                THEN NULL
                ELSE CAST(s.serious_injuries AS UNSIGNED)
            END,

            CASE
                WHEN s.visible_injuries IS NULL
                  OR LOWER(TRIM(s.visible_injuries))
                     IN ('', 'none', 'nan', '(none)')
                THEN NULL
                ELSE CAST(s.visible_injuries AS UNSIGNED)
            END,

            CASE
                WHEN s.fatalities IS NULL
                  OR LOWER(TRIM(s.fatalities))
                     IN ('', 'none', 'nan', '(none)')
                THEN NULL
                ELSE CAST(s.fatalities AS UNSIGNED)
            END

        FROM stg_crashes AS s

        LEFT JOIN dim_date AS d
            ON d.full_date =
                STR_TO_DATE(s.crash_date, '%Y-%m-%d')

        LEFT JOIN dim_location AS l
            ON l.county = CASE
                WHEN s.county IS NULL
                  OR LOWER(TRIM(s.county))
                     IN ('', 'none', 'unknown', 'null', 'nan')
                THEN 'Unknown'
                ELSE TRIM(s.county)
            END
            AND l.city = CASE
                WHEN s.city IS NULL
                  OR LOWER(TRIM(s.city))
                     IN ('', 'none', 'unknown', 'null', 'nan')
                THEN 'Unknown'
                ELSE TRIM(s.city)
            END

        LEFT JOIN dim_conditions AS c
            ON c.weather_condition = CASE
                WHEN s.weather_condition IS NULL
                  OR LOWER(TRIM(s.weather_condition))
                     IN ('', 'none', '(none)', 'unknown', 'null', 'nan')
                THEN 'Unknown'
                ELSE TRIM(s.weather_condition)
            END
            AND c.light_condition = CASE
                WHEN s.light_conditions IS NULL
                  OR LOWER(TRIM(s.light_conditions))
                     IN ('', 'none', '(none)', 'unknown', 'null', 'nan')
                THEN 'Unknown'
                ELSE TRIM(s.light_conditions)
            END
            AND c.surface_condition = CASE
                WHEN s.surface_condition IS NULL
                  OR LOWER(TRIM(s.surface_condition))
                     IN ('', 'none', '(none)', 'unknown', 'null', 'nan')
                THEN 'Unknown'
                ELSE TRIM(s.surface_condition)
            END

        LEFT JOIN dim_crash_type AS t
            ON t.kabco_severity = CASE
                WHEN s.kabco_severity IS NULL
                  OR LOWER(TRIM(s.kabco_severity))
                     IN ('', 'none', '(none)', 'unknown', 'null', 'nan')
                THEN 'Unknown'
                ELSE TRIM(s.kabco_severity)
            END
            AND t.manner_of_collision = CASE
                WHEN s.manner_of_collision IS NULL
                  OR LOWER(TRIM(s.manner_of_collision))
                     IN ('', 'none', '(none)', 'unknown', 'null', 'nan')
                THEN 'Unknown'
                ELSE TRIM(s.manner_of_collision)
            END

        WHERE s.source_row_id BETWEEN v_start AND v_end
          AND NOT EXISTS (
              SELECT 1
              FROM fact_crash AS existing
              WHERE existing.source_row_id = s.source_row_id
          );

        -- Update checkpoint in the same transaction
        UPDATE etl_batch_progress
        SET last_completed_id = v_end
        WHERE process_name = 'fact_crash';

        COMMIT;

        SET v_start = v_end + 1;
        SET v_batches_done = v_batches_done + 1;

    END WHILE;

END$$

DELIMITER ;


-- ====================================================================
-- 08 CRASH TIME AND ANIMAL FLAG: RECONSTRUCTED BATCH PROCEDURE
-- ====================================================================
-- See standalone 18_crash_enrichment_etl.sql for original source,
-- limitations, and validation. This is for a DISPOSABLE rebuild only.
-- The controller to run all batches is still needed.

DELIMITER $$
DROP PROCEDURE IF EXISTS enrich_crash_batch $$
CREATE PROCEDURE enrich_crash_batch(IN p_start BIGINT, IN p_end BIGINT)
BEGIN
    IF p_start < 1 OR p_end < p_start OR p_end - p_start >= 10000 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Batch must have 1 to 10000 source IDs';
    END IF;

    UPDATE fact_crash AS f
    JOIN stg_crashes AS s
      ON s.source_row_id = f.source_row_id
    SET
      f.crash_time = CASE
          WHEN s.crash_time IS NULL OR TRIM(s.crash_time) = ''
          THEN NULL
          ELSE CAST(TRIM(s.crash_time) AS TIME)
      END,
      f.animal_involved = CASE
          WHEN LOWER(COALESCE(s.first_harmful_event, '')) REGEXP 'animal|deer'
            OR LOWER(COALESCE(s.most_harmful_event, '')) REGEXP 'animal|deer'
          THEN 1 ELSE 0
      END
    WHERE f.source_row_id BETWEEN p_start AND p_end;
END $$
DELIMITER ;



-- ====================================================================
-- 09B NOAA ETL - RECONSTRUCTED CANDIDATE (NOT EXECUTED)
-- ====================================================================
-- Keep source imports + dimension/fact inserts in correct run order.
-- This module is shown separately because its rules still require
-- validation against the existing warehouse and original NOAA units.
-- FILE: 15_noaa_etl_candidate.sql
-- IMPORTANT: Do NOT execute this incomplete consolidated draft.

-- ================================================================
-- NOAA DIMENSION / FACT ETL - RECONSTRUCTED CANDIDATE (MySQL 8)
-- NOT a verbatim recovered original; REQUIRES validation on a
-- disposable DB populated with the original stg_noaa data.
-- DO NOT RUN in the current ga_crash_dw database.
-- Assumes dim_date and the NOAA schema already exist.
-- Source unit conversions (PRCP, temperatures, wind) must be
-- confirmed against the original NOAA export metadata.
-- ================================================================
USE ga_crash_dw;

-- Verified 2026-11-25 on existing warehouse:
-- staging rows 748578; distinct (station_id,date) 748578;
-- no null station IDs/dates; 671950 nonempty PRCP;
-- 76628 missing PRCP; 0 invalid and 0 negative nonblank PRCP.
-- finished fact_daily_weather 748578; precipitation not null 671950.

-- 1. Station dimension, one row per source station ID.
-- MAX() is a deterministic metadata selection, but if station
-- attributes vary over time, inspect the affected IDs first.
INSERT INTO dim_weather_station
    (station_id, station_name, latitude, longitude, elevation)
SELECT
    station_id,
    MAX(station_name),
    MAX(latitude),
    MAX(longitude),
    MAX(elevation)
FROM stg_noaa
WHERE station_id IS NOT NULL AND TRIM(station_id) <> ''
GROUP BY station_id;

-- 2. Weather fact: preserve every valid station/day row, including
-- rows with NULL precipitation. No precipitation-only WHERE filter.
-- Numeric source fields are VARCHAR and may contain missing values.
-- Non-numeric values become NULL; this avoids converting junk to 0.
-- Values below are CAST AS-IS, not converted to physical units.
INSERT INTO fact_daily_weather
    (weather_station_key, date_key, precipitation,
     avg_temperature, max_temperature, min_temperature, avg_wind_speed)
SELECT
    ds.weather_station_key,
    dd.date_key,
    CASE WHEN TRIM(n.prcp) REGEXP '^-?[0-9]+([.][0-9]+)?$'
         THEN CAST(n.prcp AS DECIMAL(10,2)) ELSE NULL END,
    CASE WHEN TRIM(n.tavg) REGEXP '^-?[0-9]+([.][0-9]+)?$'
         THEN CAST(n.tavg AS DECIMAL(10,2)) ELSE NULL END,
    CASE WHEN TRIM(n.tmax) REGEXP '^-?[0-9]+([.][0-9]+)?$'
         THEN CAST(n.tmax AS DECIMAL(10,2)) ELSE NULL END,
    CASE WHEN TRIM(n.tmin) REGEXP '^-?[0-9]+([.][0-9]+)?$'
         THEN CAST(n.tmin AS DECIMAL(10,2)) ELSE NULL END,
    CASE WHEN TRIM(n.awnd) REGEXP '^-?[0-9]+([.][0-9]+)?$'
         THEN CAST(n.awnd AS DECIMAL(10,2)) ELSE NULL END
FROM stg_noaa AS n
JOIN dim_weather_station AS ds ON ds.station_id = n.station_id
JOIN dim_date AS dd ON dd.full_date = n.observation_date;

-- 3. Candidate coverage definition based on complete 2021-2025
-- calendar (1826 days).
INSERT INTO weather_station_coverage
    (weather_station_key, precipitation_days, coverage_percent)
SELECT
    s.weather_station_key,
    COUNT(w.precipitation),
    ROUND(100.0 * COUNT(w.precipitation) / 1826, 2)
FROM dim_weather_station AS s
LEFT JOIN fact_daily_weather AS w
    ON w.weather_station_key = s.weather_station_key
GROUP BY s.weather_station_key;

-- 4. Post-load assertions (on disposable test DB only).
SELECT (SELECT COUNT(*) FROM stg_noaa) AS stage_rows,
       (SELECT COUNT(*) FROM fact_daily_weather) AS weather_rows,
       (SELECT COUNT(*) FROM dim_weather_station) AS stations,
       (SELECT COUNT(precipitation) FROM fact_daily_weather) AS with_prcp,
       (SELECT COUNT(*) FROM weather_station_coverage
          WHERE coverage_percent >= 50) AS stations_at_50_pct;


-- ====================================================================
-- 10A NOAA MATCHING: RECOVERED PROCEDURE (NOT YET INTEGRATION TESTED)
-- ====================================================================
-- Source: recovered from SHOW CREATE PROCEDURE on the working database.
-- Portable changes: removed root@localhost DEFINER; changed original
-- recovery-only batch floor (11001) to 1 for clean installs.
-- CAUTION: staging file import/controller missing; DO NOT RUN THIS BUILD YET.
-- The original procedure changes SQL_SAFE_UPDATES; test its behavior in
-- a disposable database before regarding this script as executable.

CREATE TABLE IF NOT EXISTS station_match_progress (
    batch_start BIGINT PRIMARY KEY,
    batch_end BIGINT NOT NULL,
    matched_count INT NOT NULL
);

DROP PROCEDURE IF EXISTS match_crash_station_batch;
DELIMITER $$
CREATE PROCEDURE match_crash_station_batch(
    IN p_start BIGINT,
    IN p_end BIGINT
)
BEGIN
    DECLARE v_matches INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET SQL_SAFE_UPDATES = 1;
        RESIGNAL;
    END;

    -- Validate each batch range (at most 10,000 source IDs).
    IF p_start < 1
       OR p_end < p_start
       OR p_end - p_start >= 10000 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid batch range';
    END IF;

    -- Never repeat an already completed batch.
    IF EXISTS (
        SELECT 1
        FROM station_match_progress
        WHERE batch_start = p_start
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Batch already completed';
    END IF;

    DROP TEMPORARY TABLE IF EXISTS temp_station_matches;

    CREATE TEMPORARY TABLE temp_station_matches AS
    WITH sample_crashes AS (
        SELECT
            source_row_id,
            CAST(latitude AS DOUBLE) AS crash_lat,
            CAST(longitude AS DOUBLE) AS crash_lon
        FROM stg_crashes
        WHERE source_row_id BETWEEN p_start AND p_end
          AND latitude IS NOT NULL
          AND longitude IS NOT NULL
          AND TRIM(latitude) <> ''
          AND TRIM(longitude) <> ''
          AND CAST(latitude AS DECIMAL(13,10))
              BETWEEN 30 AND 35.5
          AND CAST(longitude AS DECIMAL(13,10))
              BETWEEN -86 AND -80
    ),
    candidate_distances AS (
        SELECT
            c.source_row_id,
            s.weather_station_key,
            6371 * 2 * ASIN(
                SQRT(
                    LEAST(1,
                        POW(SIN(RADIANS(
                            s.latitude - c.crash_lat
                        ) / 2), 2)
                        + COS(RADIANS(c.crash_lat))
                        * COS(RADIANS(s.latitude))
                        * POW(SIN(RADIANS(
                            s.longitude - c.crash_lon
                        ) / 2), 2)
                    )
                )
            ) AS distance_km
        FROM sample_crashes c
        JOIN dim_weather_station s
            ON s.latitude BETWEEN
                c.crash_lat - (25 / 111.32)
                AND c.crash_lat + (25 / 111.32)
           AND s.longitude BETWEEN
                c.crash_lon -
                (25 / (111.32 *
                    COS(RADIANS(c.crash_lat))))
                AND c.crash_lon +
                (25 / (111.32 *
                    COS(RADIANS(c.crash_lat))))
        JOIN weather_station_coverage cov
            ON s.weather_station_key =
               cov.weather_station_key
        WHERE cov.coverage_percent >= 50
    ),
    ranked_matches AS (
        SELECT
            source_row_id,
            weather_station_key,
            distance_km,
            ROW_NUMBER() OVER (
                PARTITION BY source_row_id
                ORDER BY distance_km, weather_station_key
            ) AS station_rank
        FROM candidate_distances
        WHERE distance_km <= 25
    )
    SELECT
        source_row_id,
        weather_station_key,
        ROUND(distance_km, 2) AS distance_km
    FROM ranked_matches
    WHERE station_rank = 1;

    SELECT COUNT(*) INTO v_matches
    FROM temp_station_matches;

    SET SQL_SAFE_UPDATES = 0;

    START TRANSACTION;

    UPDATE fact_crash f
    JOIN temp_station_matches m
        ON f.source_row_id = m.source_row_id
    SET
        f.weather_station_key = m.weather_station_key,
        f.station_distance_km = m.distance_km
    WHERE f.source_row_id BETWEEN p_start AND p_end
      AND f.weather_station_key IS NULL;

    INSERT INTO station_match_progress (
        batch_start,
        batch_end,
        matched_count
    )
    VALUES (
        p_start,
        p_end,
        v_matches
    );

    COMMIT;

    SET SQL_SAFE_UPDATES = 1;

    DROP TEMPORARY TABLE IF EXISTS temp_station_matches;

END$$
DELIMITER ;

-- ====================================================================
-- 10B NOAA MATCHING CONTROLLER - HISTORICAL, NOT READY TO RUN
-- ====================================================================

-- 
-- USE ga_crash_dw;
-- 
-- DROP PROCEDURE IF EXISTS run_station_matching;
-- 
-- DELIMITER $$
-- 
-- CREATE PROCEDURE run_station_matching()
-- BEGIN
--     DECLARE v_start BIGINT DEFAULT 21001;
--     DECLARE v_end BIGINT;
--     DECLARE v_max BIGINT;
-- 
--     SELECT MAX(source_row_id)
--     INTO v_max
--     FROM fact_crash;
-- 
--     WHILE v_start <= v_max DO
-- 
--         SET v_end = LEAST(v_start + 9999, v_max);
-- 
--         IF NOT EXISTS (
--             SELECT 1
--             FROM station_match_progress
--             WHERE batch_start = v_start
--               AND batch_end = v_end
--         ) THEN
--             CALL match_crash_station_batch(
--                 v_start,
--                 v_end
--             );
--         END IF;
-- 
--         SET v_start = v_end + 1;
-- 
--     END WHILE;
-- END$$
-- 
-- DELIMITER ;
-- 
-- 
-- 
-- 
-- 
-- 
-- CALL run_station_matching();


-- ====================================================================
-- 11 ORIGINAL QUALITY CHECKS
-- ====================================================================

USE ga_crash_dw;

-- ==========================================
-- GRAIN CHECK: ONE ROW PER SOURCE CRASH
-- ==========================================

SELECT
    source_row_id,
    COUNT(*) AS duplicate_count
FROM fact_crash
GROUP BY source_row_id
HAVING COUNT(*) > 1;


-- ==========================================
-- FOREIGN KEY / ORPHAN CHECKS
-- ==========================================

SELECT 'Date' AS dimension_name,
       COUNT(*) AS orphan_rows
FROM fact_crash f
LEFT JOIN dim_date d
    ON f.date_key = d.date_key
WHERE d.date_key IS NULL

UNION ALL

SELECT 'Location', COUNT(*)
FROM fact_crash f
LEFT JOIN dim_location l
    ON f.location_key = l.location_key
WHERE l.location_key IS NULL

UNION ALL

SELECT 'Conditions', COUNT(*)
FROM fact_crash f
LEFT JOIN dim_conditions c
    ON f.conditions_key = c.conditions_key
WHERE c.conditions_key IS NULL

UNION ALL

SELECT 'Crash Type', COUNT(*)
FROM fact_crash f
LEFT JOIN dim_crash_type t
    ON f.crash_type_key = t.crash_type_key
WHERE t.crash_type_key IS NULL;

-- ==========================================
-- SOURCE-TO-FACT RECONCILIATION
-- ==========================================

SELECT
    (SELECT COUNT(*) FROM stg_crashes) AS source_rows,
    (SELECT COUNT(*) FROM fact_crash) AS loaded_rows,
    (
        (SELECT COUNT(*) FROM stg_crashes)
        -
        (SELECT COUNT(*) FROM fact_crash)
    ) AS difference;
