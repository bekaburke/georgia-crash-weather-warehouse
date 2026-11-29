
USE ga_crash_dw;

-- ============================================
-- PERFORMANCE TEST 1: BASELINE
-- Composite station/date index disabled
-- for this query only.
-- ============================================

EXPLAIN ANALYZE
SELECT
    weather_station_key,
    date_key,
    precipitation
FROM fact_daily_weather
    IGNORE INDEX (uq_station_date)
WHERE weather_station_key = 1
  AND date_key BETWEEN 1 AND 1826;



-- ============================================
-- PERFORMANCE TEST 2: OPTIMIZED
-- Existing composite index available
-- ============================================

EXPLAIN ANALYZE
SELECT
    weather_station_key,
    date_key,
    precipitation
FROM fact_daily_weather
WHERE weather_station_key = 1
  AND date_key BETWEEN 1 AND 1826;






-- ============================================
-- PHYSICAL OPTIMIZATION: MEASURED RESULTS
-- ============================================

-- Optimization:
-- Composite B-tree index uq_station_date
-- on (weather_station_key, date_key).

-- BASELINE (index ignored for this query):
-- Access method: Full table scan
-- Rows scanned: 748,578
-- Rows returned: 464
-- Execution time: 583 ms

-- OPTIMIZED (index available):
-- Access method: Index range scan
-- Rows scanned by index operation: 464
-- Rows returned: 464
-- Execution time: 1.78 ms

-- Observed speedup: approximately 327.5x
-- Observed time reduction: approximately 99.69%

-- INTERPRETATION:
-- The composite index reduced the number of
-- rows examined for this station/date lookup
-- and substantially improved execution time.

-- Both queries returned the same 464 records.

-- METHODOLOGY:
-- Compared the same SELECT using EXPLAIN ANALYZE,
-- first with IGNORE INDEX (uq_station_date),
-- then with the existing index available.

-- LIMITATION:
-- These measurements represent one observed
-- execution of each query. Repeated tests
-- are needed to assess timing variability.
--
-- This is an index-available comparison,
-- not a historical pre-creation benchmark.
