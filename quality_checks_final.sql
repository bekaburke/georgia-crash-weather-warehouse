-- READ-ONLY FINAL DATA QUALITY CHECKS
USE ga_crash_dw;

SELECT (SELECT COUNT(*) FROM stg_crashes) AS staging_rows,
       (SELECT COUNT(*) FROM fact_crash) AS fact_rows,
       (SELECT COUNT(*) FROM stg_crashes) -
       (SELECT COUNT(*) FROM fact_crash) AS row_difference;

SELECT COUNT(*) AS fact_rows,
       SUM(crash_time IS NULL) AS missing_crash_times,
       SUM(animal_involved=1) AS animal_related,
       SUM(animal_involved=0) AS not_identified_as_animal,
       SUM(animal_involved IS NULL) AS unclassified
FROM fact_crash;

SELECT COUNT(weather_station_key) AS matched_station,
       SUM(weather_station_key IS NULL) AS unmatched_station,
       ROUND(AVG(station_distance_km),2) AS avg_distance_km,
       MAX(station_distance_km) AS max_distance_km
FROM fact_crash;

SHOW INDEX FROM fact_daily_weather;

-- Only one daily-weather record per station/date is guaranteed by
-- uq_station_date, provided that index exists with Non_unique = 0.
-- Optional independent duplicate test (scan may take time):
-- SELECT weather_station_key,date_key,COUNT(*)
-- FROM fact_daily_weather
-- GROUP BY weather_station_key,date_key HAVING COUNT(*)>1 LIMIT 10;

SELECT COUNT(*) AS geographically_matched,
       SUM(w.precipitation IS NOT NULL) AS with_precipitation,
       SUM(w.precipitation IS NULL) AS missing_precipitation
FROM fact_crash f LEFT JOIN fact_daily_weather w
 ON f.weather_station_key=w.weather_station_key
 AND f.date_key=w.date_key
WHERE f.weather_station_key IS NOT NULL;

-- FK checks from original 08_quality_checks.sql are in schema_load_DRAFT.sql.
