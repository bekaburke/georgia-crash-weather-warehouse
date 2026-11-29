-- NOTE: The original tested SQL statements are unchanged; only annotations/order were adjusted.
-- Q3C was executed in the user warehouse; all queries should be rerun before final submission if a clean build is used.

-- ===============================================================
-- FINAL OLAP DEMONSTRATIONS -- GEORGIA CRASH DATA WAREHOUSE
-- ===============================================================
-- Research questions: (1) history/geography, (2) animals,
--                     (3) precipitation/crash associations.
-- Four proposed live demo sequences:
-- Demo 1: Q1A annual severity (roll-up + pivot)
-- Demo 2: Q1B county ranking + city drill-down (roll-up/drill-down)
-- Demo 3: Q2A seasonality + Q2C multi-dimension dice (slice/pivot/dice)
-- Demo 4: Q3A precipitation frequency + Q3C animal/weather comparison (two fact tables)
-- Q2B and Q3B are additional supporting analyses; Q3C extends the weather study.
-- For each demo show the corresponding C1-Cn steps on slides,
-- run SQL live, and explain the business inference.
-- Course assigned query: NOT IDENTIFIED in the supplied scripts; add if required.
-- These statements were reorganized/comment-audited, NOT re-executed.
-- ===============================================================


USE ga_crash_dw;

-- ============================================
-- RESEARCH QUESTION 1
-- Historical Crash Frequency and Severity
-- ============================================

-- BUSINESS QUESTION 1A:
-- How have statewide crash totals and
-- KABCO severity patterns changed annually
-- from 2021 through 2025?

-- DECISION-MAKERS:
-- GDOT transportation safety planners

-- OLAP DECOMPOSITION:
-- C1: Roll-up Date: day -> year, grouped by KABCO.
-- C2: Pivot KABCO categories to columns (SUM(CASE)).
-- The 2021-2025 WHERE clause limits the study window;
-- it is NOT multidimensional dice.
-- Additional SQL analysis (not an OLAP operation):
-- Calculate year-over-year crash change
-- and fatal-severity crash percentage.

WITH annual_severity AS (
    SELECT
        d.year_number AS crash_year,
        ct.kabco_severity,
        SUM(f.crash_count) AS crash_total
    FROM fact_crash f
    JOIN dim_date d
        ON f.date_key = d.date_key
    JOIN dim_crash_type ct
        ON f.crash_type_key = ct.crash_type_key
    WHERE d.year_number BETWEEN 2021 AND 2025
    GROUP BY
        d.year_number,
        ct.kabco_severity
),
annual_pivot AS (
    SELECT
        crash_year,
        SUM(crash_total) AS total_crashes,

        SUM(CASE
            WHEN kabco_severity LIKE '(K)%'
            THEN crash_total ELSE 0
        END) AS fatal_crashes,

        SUM(CASE
            WHEN kabco_severity LIKE '(A)%'
            THEN crash_total ELSE 0
        END) AS serious_injury_crashes,

        SUM(CASE
            WHEN kabco_severity LIKE '(B)%'
            THEN crash_total ELSE 0
        END) AS minor_injury_crashes,

        SUM(CASE
            WHEN kabco_severity LIKE '(C)%'
            THEN crash_total ELSE 0
        END) AS possible_injury_crashes,

        SUM(CASE
            WHEN kabco_severity LIKE '(O)%'
            THEN crash_total ELSE 0
        END) AS no_injury_crashes,

        SUM(CASE
            WHEN kabco_severity = 'Unknown'
            THEN crash_total ELSE 0
        END) AS unknown_severity_crashes

    FROM annual_severity
    GROUP BY crash_year
),
year_comparison AS (
    SELECT
        a.*,
        LAG(total_crashes) OVER (
            ORDER BY crash_year
        ) AS previous_year_crashes
    FROM annual_pivot a
)
SELECT
    crash_year,
    total_crashes,
    fatal_crashes,
    serious_injury_crashes,
    minor_injury_crashes,
    possible_injury_crashes,
    no_injury_crashes,
    unknown_severity_crashes,

    ROUND(
        100.0 * fatal_crashes
        / NULLIF(total_crashes, 0), 3
    ) AS fatal_crash_percent,

    ROUND(
        100.0 * (
            total_crashes - previous_year_crashes
        ) / NULLIF(previous_year_crashes, 0),
        2
    ) AS yoy_change_percent

FROM year_comparison
ORDER BY crash_year;




-- ============================================
-- QUERY 1A: BUSINESS INFERENCE
-- ============================================

-- Georgia crash totals declined by 5.68% from
-- 2021 to 2025.

-- Fatal-severity crashes declined from
-- 1,759 in 2021 to 1,248 in 2025.

-- Unknown severity classifications increased
-- substantially in 2025 (10,991 records).

-- Decision supported:
-- Transportation planners can evaluate
-- long-term crash trends while investigating
-- changes in severity-data completeness.

-- OLAP CROSSWALK:
-- C1: Roll-up (annual_severity GROUP BY year, KABCO).
-- C2: Pivot (annual_pivot SUM(CASE WHEN ...)).
-- Study-year filter and LAG YoY calculation are
-- SQL supporting steps, not distinct OLAP operations.


USE ga_crash_dw;

-- ============================================
-- RESEARCH QUESTION 1
-- BUSINESS QUESTION 1B
-- Geographic Crash Concentrations
-- ============================================

-- Decision-maker:
-- GDOT and county transportation planners

-- C1: Roll-up Location to county and Date to year
--     (county_year GROUP BY county, year).
-- Supporting SQL analysis: rank within each year,
-- count years in top 10, and rank five-year totals.
-- Ranking is NOT itself an OLAP operation.
-- Follow with the county -> city drill-down query.

WITH county_year AS (
    SELECT
        l.county,
        d.year_number AS crash_year,
        SUM(f.crash_count) AS crashes
    FROM fact_crash f
    JOIN dim_location l
        ON f.location_key = l.location_key
    JOIN dim_date d
        ON f.date_key = d.date_key
    WHERE l.county <> 'Unknown'
      AND d.year_number BETWEEN 2021 AND 2025
    GROUP BY
        l.county,
        d.year_number
),
yearly_rankings AS (
    SELECT
        county,
        crash_year,
        crashes,
        ROW_NUMBER() OVER (
            PARTITION BY crash_year
            ORDER BY crashes DESC, county
        ) AS county_rank
    FROM county_year
)
SELECT
    county,
    SUM(crashes) AS five_year_crashes,
    ROUND(AVG(crashes), 0)
        AS average_annual_crashes,

    SUM(
        CASE WHEN county_rank <= 10
        THEN 1 ELSE 0 END
    ) AS years_in_top_10,

    MIN(crashes) AS lowest_annual_count,
    MAX(crashes) AS highest_annual_count

FROM yearly_rankings
GROUP BY county
ORDER BY five_year_crashes DESC
LIMIT 15;


-- ============================================
-- QUERY 1B: BUSINESS INFERENCE
-- ============================================

-- Fulton County had the highest five-year
-- crash total: 269,567 records.

-- Nine counties appeared in the annual
-- top ten for all five years:
-- Fulton, DeKalb, Gwinnett, Cobb, Chatham,
-- Clayton, Henry, Richmond, and Hall.

-- These persistent concentrations may
-- warrant further transportation safety
-- analysis and resource prioritization.

-- LIMITATION:
-- These are absolute crash counts, not
-- traffic-volume-adjusted crash rates.
-- Unknown counties were excluded from
-- county rankings but remain in statewide
-- crash totals.



USE ga_crash_dw;

-- ============================================
-- QUERY 1B - GEOGRAPHIC DRILL-DOWN
-- ============================================

-- C1: Roll-up to county (prior Q1B result).
-- C2: Restrict the location set to Fulton/DeKalb.
-- C3: Drill-down: county -> city (GROUP BY county,city).
-- City rank and county share are supporting SQL
-- calculations, not separate OLAP operations.

WITH city_totals AS (
    SELECT
        l.county,
        l.city,
        SUM(f.crash_count) AS total_crashes
    FROM fact_crash f
    JOIN dim_location l
        ON f.location_key = l.location_key
    JOIN dim_date d
        ON f.date_key = d.date_key
    WHERE l.county IN ('Fulton', 'DeKalb')
      AND d.year_number BETWEEN 2021 AND 2025
    GROUP BY
        l.county,
        l.city
),
ranked_cities AS (
    SELECT
        county,
        city,
        total_crashes,
        ROW_NUMBER() OVER (
            PARTITION BY county
            ORDER BY total_crashes DESC, city
        ) AS city_rank,
        ROUND(
            100.0 * total_crashes /
            NULLIF(
                SUM(total_crashes) OVER (
                    PARTITION BY county
                ), 0
            ), 2
        ) AS percent_of_county
    FROM city_totals
)
SELECT
    county,
    city,
    total_crashes,
    percent_of_county,
    city_rank
FROM ranked_cities
WHERE city_rank <= 10
ORDER BY county, city_rank;




-- GEOGRAPHIC DRILL-DOWN FINDINGS:
--
-- DeKalb County:
-- Unincorporated = 101,055 crashes
-- 54.15% of county total.
--
-- Fulton County:
-- Atlanta = 168,231 crashes
-- 62.41% of county total.
--
-- INTERPRETATION:
-- Crash concentrations differ substantially
-- within high-volume counties.
--
-- DeKalb's largest category is unincorporated
-- areas, while Fulton is concentrated
-- within the Atlanta city classification.
--
-- DECISION SUPPORTED:
-- County-level rankings alone may conceal
-- important subcounty differences.
-- Additional city-level and roadway analysis
-- can guide targeted safety investigations.
--
-- HIERARCHY LIMITATION:
-- Unincorporated areas are retained as a
-- distinct reporting category, not
-- assigned to an artificial city.




-- ============================================
-- RESEARCH QUESTION 2
-- Animal-Related Crash Patterns
-- ============================================

-- BUSINESS QUESTION:
-- How do animal-related crash frequency
-- and severity vary across Georgia counties,
-- seasons, and years?

-- DECISION-MAKERS:
-- GDOT transportation safety planners
-- and wildlife management agencies.

-- ANALYSIS 2A:
-- Monthly and annual patterns in
-- animal-related crashes.

-- OLAP DECOMPOSITION:
-- C1: Slice: animal_involved = 1.
-- C2: Roll-up Date from day to month across years.
-- C3: Pivot year to columns (SUM(CASE WHEN year ...)).
-- Compare monthly patterns using the output;
-- the comparison itself is not a separate OLAP operation.

SELECT
    d.month_number,
    d.month_name,

    SUM(CASE WHEN d.year_number = 2021
        THEN f.crash_count ELSE 0 END) AS y2021,

    SUM(CASE WHEN d.year_number = 2022
        THEN f.crash_count ELSE 0 END) AS y2022,

    SUM(CASE WHEN d.year_number = 2023
        THEN f.crash_count ELSE 0 END) AS y2023,

    SUM(CASE WHEN d.year_number = 2024
        THEN f.crash_count ELSE 0 END) AS y2024,

    SUM(CASE WHEN d.year_number = 2025
        THEN f.crash_count ELSE 0 END) AS y2025,

    SUM(f.crash_count) AS five_year_total

FROM fact_crash f
JOIN dim_date d
    ON f.date_key = d.date_key

WHERE f.animal_involved = 1
  AND d.year_number BETWEEN 2021 AND 2025

GROUP BY
    d.month_number,
    d.month_name

ORDER BY d.month_number;




-- ============================================
-- QUERY 2A: BUSINESS INFERENCE
-- ============================================

-- Total animal-related crashes: 95,752
-- Study period: 2021-2025

-- November had the highest number of
-- animal-related crashes in all five years.

-- November total: 19,744
-- October total: 14,155
-- October + November: 33,899 (35.4%)

-- August had the lowest total: 4,312.

-- INTERPRETATION:
-- Animal-related crashes exhibit a strong
-- and consistent seasonal concentration
-- during October and November.

-- DECISION SUPPORTED:
-- Transportation planners could prioritize
-- wildlife warning campaigns and targeted
-- safety investigations before the
-- October-November peak.

-- LIMITATION:
-- Crash counts do not establish causation.
-- Traffic exposure and seasonal wildlife
-- activity were not independently measured.






-- ============================================
-- RESEARCH QUESTION 2
-- ANALYSIS 2B: Geography, Season, Severity
-- ============================================

-- BUSINESS QUESTION:
-- Which Georgia counties have the highest
-- animal-related crash totals, and what
-- proportion occurs during October-November?
-- How many involve fatal or serious injury?

-- DECISION-MAKERS:
-- GDOT and wildlife safety planners

-- OLAP DECOMPOSITION:
-- C1: Slice: animal_involved = 1.
-- C2: Roll-up Location to county (GROUP BY county).
-- C3: Pivot-style conditional aggregation of
--     Oct-Nov and K/A categories into columns.
-- CAUTION: October-November and K/A appear inside
-- CASE expressions, so this is NOT a WHERE-based dice.
-- See Query 2C for the explicit multi-dimension dice.

SELECT
    l.county,

    SUM(f.crash_count) AS total_animal_crashes,

    SUM(CASE
        WHEN d.month_number IN (10, 11)
        THEN f.crash_count ELSE 0
    END) AS oct_nov_crashes,

    ROUND(
        100.0 * SUM(CASE
            WHEN d.month_number IN (10, 11)
            THEN f.crash_count ELSE 0
        END) / NULLIF(SUM(f.crash_count), 0),
        2
    ) AS oct_nov_percent,

    SUM(CASE
        WHEN ct.kabco_severity LIKE '(K)%'
        THEN f.crash_count ELSE 0
    END) AS fatal_crashes,

    SUM(CASE
        WHEN ct.kabco_severity LIKE '(A)%'
        THEN f.crash_count ELSE 0
    END) AS serious_injury_crashes,

    SUM(CASE
        WHEN ct.kabco_severity LIKE '(K)%'
          OR ct.kabco_severity LIKE '(A)%'
        THEN f.crash_count ELSE 0
    END) AS severe_crashes

FROM fact_crash f

JOIN dim_date d
    ON f.date_key = d.date_key

JOIN dim_location l
    ON f.location_key = l.location_key

JOIN dim_crash_type ct
    ON f.crash_type_key = ct.crash_type_key

WHERE f.animal_involved = 1
  AND l.county <> 'Unknown'
  AND d.year_number BETWEEN 2021 AND 2025

GROUP BY l.county

ORDER BY total_animal_crashes DESC
LIMIT 15;



-- ============================================
-- QUERY 2B: BUSINESS INFERENCE
-- ============================================

-- Hall County had the highest animal-related
-- crash count among identified counties:
-- 2,625 records.

-- October-November accounted for 37.14%
-- of Hall County's animal-related crashes.

-- Across the seven highest-count counties,
-- October-November represented approximately
-- 35% to 38% of animal-related crashes.

-- Fulton County had 19 crashes classified
-- as fatal or suspected serious injury,
-- compared with Hall County's 7.

-- INTERPRETATION:
-- Seasonal concentration is apparent
-- across multiple high-count counties.
-- Crash frequency and severe crash counts
-- do not necessarily rank counties
-- in the same order.

-- DECISION SUPPORTED:
-- GDOT could investigate targeted seasonal
-- wildlife safety interventions and
-- prioritize locations using both crash
-- frequency and severity.

-- LIMITATIONS:
-- Raw counts are not adjusted for
-- traffic exposure.
-- The animal flag identifies animal/deer
-- classifications in harmful-event fields.
-- Unknown counties remain in statewide
-- totals but are excluded from this ranking.





-- ============================================
-- RESEARCH QUESTION 2
-- ANALYSIS 2C: MULTIDIMENSIONAL DICE
-- ============================================

-- BUSINESS QUESTION:
-- How do serious and fatal animal-related
-- crashes compare across selected counties
-- during October and November?

-- DECISION-MAKERS:
-- GDOT and wildlife safety planners

-- OLAP DECOMPOSITION:
-- C1: Slice: animal_involved = 1.
-- C2: Dice: restrict Location to five counties,
--     Date to Oct/Nov, and Crash Type to K/A
--     using WHERE predicates on multiple dimensions.
-- C3: Roll-up to county, year, and month with GROUP BY.
-- ORDER BY is display ordering, not an OLAP operation.

SELECT
    l.county,
    d.year_number AS crash_year,
    d.month_number,
    d.month_name,

    SUM(f.crash_count) AS severe_animal_crashes

FROM fact_crash f

JOIN dim_date d
    ON f.date_key = d.date_key

JOIN dim_location l
    ON f.location_key = l.location_key

JOIN dim_crash_type ct
    ON f.crash_type_key = ct.crash_type_key

WHERE f.animal_involved = 1

  -- C2: Geographic restriction
  AND l.county IN (
      'Hall',
      'Gwinnett',
      'Fayette',
      'Henry',
      'Fulton'
  )

  -- C2: Seasonal restriction
  AND d.month_number IN (10, 11)

  -- C2: Severity restriction
  AND (
      ct.kabco_severity LIKE '(K)%'
      OR ct.kabco_severity LIKE '(A)%'
  )

  AND d.year_number BETWEEN 2021 AND 2025

GROUP BY
    l.county,
    d.year_number,
    d.month_number,
    d.month_name

ORDER BY
    l.county,
    crash_year,
    d.month_number;


-- ============================================
-- QUERY 2C: BUSINESS INFERENCE
-- ============================================

-- DICE DIMENSIONS:
-- Location: Hall, Gwinnett, Fayette,
--           Henry, and Fulton counties.
-- Date: October and November, 2021-2025.
-- Crash Type: Fatal (K) and Serious (A).
-- Additional slice: animal_involved = 1.

-- RESULT:
-- 11 severe animal-related crash records
-- met all filtering criteria.

-- Fulton:   5
-- Fayette:  2
-- Gwinnett: 2
-- Hall:     1
-- Henry:    1

-- INTERPRETATION:
-- The multidimensional dice isolates
-- serious and fatal animal-related crashes
-- across specific counties and months.

-- DECISION SUPPORTED:
-- These results can support targeted
-- investigation of severe animal-related
-- collisions in selected locations.

-- LIMITATION:
-- Small counts should not be interpreted
-- as evidence of greater or lesser risk.
-- Comparing severe-crash proportions
-- requires an appropriate denominator.





-- ============================================
-- RESEARCH QUESTION 3
-- NOAA Precipitation and Georgia Crashes
-- ============================================

-- BUSINESS QUESTION 3A:
-- Do station-days with recorded precipitation
-- have different crash frequencies than
-- station-days without precipitation?

-- DECISION-MAKERS:
-- GDOT traffic safety and weather-response
-- planners.

-- OLAP DECOMPOSITION:
-- C1: Roll-up crashes to station-day (daily_crashes).
-- C2: Slice weather to dates 2021-2025 with
--     observed, nonnegative precipitation.
-- C3: Roll-up station-days to year and wet/dry class.
-- Fact-to-fact join at station/date and the calculated
-- per-100-station-day rate are supporting SQL logic,
-- not standalone OLAP operations.

WITH daily_crashes AS (
    SELECT
        weather_station_key,
        date_key,
        SUM(crash_count) AS crash_total
    FROM fact_crash
    WHERE weather_station_key IS NOT NULL
    GROUP BY
        weather_station_key,
        date_key
),
weather_comparison AS (
    SELECT
        d.year_number AS crash_year,

        CASE
            WHEN w.precipitation = 0
                THEN 'Dry'
            WHEN w.precipitation > 0
                THEN 'Wet'
        END AS precipitation_class,

        COALESCE(c.crash_total, 0)
            AS daily_crash_total

    FROM fact_daily_weather w

    JOIN dim_date d
        ON w.date_key = d.date_key

    LEFT JOIN daily_crashes c
        ON w.weather_station_key =
           c.weather_station_key
       AND w.date_key = c.date_key

    JOIN weather_station_coverage cov
        ON w.weather_station_key =
           cov.weather_station_key

    WHERE d.year_number BETWEEN 2021 AND 2025
      AND w.precipitation IS NOT NULL
      AND w.precipitation >= 0
      AND cov.coverage_percent >= 50
)
SELECT
    crash_year,
    precipitation_class,

    COUNT(*) AS observed_station_days,

    SUM(daily_crash_total) AS total_crashes,

    ROUND(
        100.0 * SUM(daily_crash_total)
        / NULLIF(COUNT(*), 0),
        2
    ) AS crashes_per_100_station_days

FROM weather_comparison

GROUP BY
    crash_year,
    precipitation_class

ORDER BY
    crash_year,
    precipitation_class;





-- ============================================
-- QUERY 3A: BUSINESS INFERENCE
-- ============================================

-- Across all five years, wet station-days
-- had higher matched crash frequencies
-- per 100 observed station-days.

-- Relative wet-vs-dry differences:
-- 2021: +6.8%
-- 2022: +2.6%
-- 2023: +4.0%
-- 2024: +3.3%
-- 2025: +3.9%

-- Total records with precipitation:
-- Dry station-days: 1,043,866
-- Wet station-days:   515,346
-- Combined:         1,559,212

-- INTERPRETATION:
-- Higher crash frequency was consistently
-- associated with wet station-days.

-- DECISION SUPPORTED:
-- GDOT could investigate whether
-- precipitation-sensitive locations warrant
-- targeted safety measures.

-- LIMITATIONS:
-- Association does not establish causation.
-- Daily precipitation does not establish
-- weather at the exact crash time.
-- No adjustment for traffic exposure.
-- Station-day rates are not roadway crash
-- rates per vehicle-mile traveled.






-- =============================================
-- RESEARCH QUESTION 3
-- ANALYSIS 3B: PRECIPITATION AND CRASH SEVERITY
-- =============================================

-- BUSINESS QUESTION:
-- How does crash severity differ between
-- wet and dry station-days across seasons?

-- DECISION-MAKERS:
-- GDOT safety and roadway maintenance planners

-- OLAP DECOMPOSITION:
-- C1: Slice to crashes with known precipitation.
-- C2: Roll-up Date day -> calendar season; summarize
--     crash counts and K/A-category crash counts.
-- C3: Pivot wet/dry to columns using MAX(CASE ...).
-- K/A severity is conditional aggregation, not dice;
-- explicit multidimensional dice is demonstrated in 2C.
-- Q3B includes all matched observations with known precipitation;
-- Q3A/Q3C also apply the >=50% station-coverage filter.

WITH classified_crashes AS (
    SELECT
        f.crash_count,

        CASE
            WHEN d.month_number IN (12, 1, 2)
                THEN 'Winter'
            WHEN d.month_number IN (3, 4, 5)
                THEN 'Spring'
            WHEN d.month_number IN (6, 7, 8)
                THEN 'Summer'
            ELSE 'Fall'
        END AS season,

        CASE
            WHEN w.precipitation = 0 THEN 'Dry'
            WHEN w.precipitation > 0 THEN 'Wet'
        END AS precipitation_class,

        CASE
            WHEN ct.kabco_severity LIKE '(K)%'
              OR ct.kabco_severity LIKE '(A)%'
                THEN 1
            ELSE 0
        END AS severe_crash

    FROM fact_crash f

    JOIN dim_date d
        ON f.date_key = d.date_key

    JOIN dim_crash_type ct
        ON f.crash_type_key = ct.crash_type_key

    JOIN fact_daily_weather w
        ON f.weather_station_key =
           w.weather_station_key
       AND f.date_key = w.date_key

    WHERE d.year_number BETWEEN 2021 AND 2025
      AND w.precipitation IS NOT NULL
      AND w.precipitation >= 0
),
seasonal_summary AS (
    SELECT
        season,
        precipitation_class,

        SUM(crash_count) AS total_crashes,

        SUM(
            CASE WHEN severe_crash = 1
            THEN crash_count ELSE 0 END
        ) AS severe_crashes

    FROM classified_crashes
    GROUP BY season, precipitation_class
),
seasonal_rates AS (
    SELECT
        season,
        precipitation_class,
        total_crashes,
        severe_crashes,

        ROUND(
            100.0 * severe_crashes /
            NULLIF(total_crashes, 0),
            3
        ) AS severe_percent

    FROM seasonal_summary
)
SELECT
    season,

    MAX(CASE WHEN precipitation_class = 'Dry'
        THEN total_crashes END) AS dry_crashes,

    MAX(CASE WHEN precipitation_class = 'Wet'
        THEN total_crashes END) AS wet_crashes,

    MAX(CASE WHEN precipitation_class = 'Dry'
        THEN severe_crashes END) AS dry_severe,

    MAX(CASE WHEN precipitation_class = 'Wet'
        THEN severe_crashes END) AS wet_severe,

    MAX(CASE WHEN precipitation_class = 'Dry'
        THEN severe_percent END) AS dry_severe_pct,

    MAX(CASE WHEN precipitation_class = 'Wet'
        THEN severe_percent END) AS wet_severe_pct,

    ROUND(
        MAX(CASE WHEN precipitation_class = 'Wet'
            THEN severe_percent END)
        -
        MAX(CASE WHEN precipitation_class = 'Dry'
            THEN severe_percent END),
        3
    ) AS difference_percentage_points

FROM seasonal_rates

GROUP BY season

ORDER BY FIELD(
    season, 'Winter', 'Spring', 'Summer', 'Fall'
);





-- ============================================
-- QUERY 3B: BUSINESS INFERENCE
-- ============================================

-- STUDY PERIOD: 2021-2025

-- Across all four seasons, crashes associated
-- with wet station-days had a lower observed
-- K/A severity percentage than those
-- associated with dry station-days.

-- WINTER:
-- Dry: 2.093% | Wet: 1.925%
-- Difference: -0.168 percentage points

-- SPRING:
-- Dry: 2.386% | Wet: 2.058%
-- Difference: -0.328 percentage points

-- SUMMER:
-- Dry: 2.442% | Wet: 2.256%
-- Difference: -0.186 percentage points

-- FALL:
-- Dry: 2.240% | Wet: 2.050%
-- Difference: -0.190 percentage points

-- INTERPRETATION:
-- Although wet station-days were associated
-- with higher crash frequencies in Query 3A,
-- crashes linked to wet station-days had
-- lower observed proportions of fatal or
-- serious-injury classifications.

-- DECISION SUPPORTED:
-- Transportation planners should evaluate
-- both crash frequency and severity when
-- investigating weather-related safety risks.

-- LIMITATIONS:
-- These results demonstrate association,
-- not causation.
--
-- Daily station precipitation does not
-- establish rainfall at crash time.
--
-- Traffic exposure and driving conditions
-- were not controlled.
--
-- Unknown KABCO classifications remain
-- in the total-crash denominators.
--
-- Further analysis should compare only
-- crashes with known severity categories.



-- ============================================
-- RESEARCH QUESTION 3
-- ANALYSIS 3C: ANIMAL CRASHES AND PRECIPITATION
-- ============================================

-- BUSINESS QUESTION:
-- How do animal-related crash frequency and
-- fatal/serious-injury severity differ between
-- wet and dry NOAA station-days, 2021-2025?

-- DECISION-MAKERS:
-- GDOT transportation safety planners and
-- wildlife management agencies.

-- OLAP OPERATIONS:
-- C1: Slice crashes to animal_involved = 1.
-- C2: Roll up animal crashes to station/day.
-- C3: Combine crash and NOAA weather facts
--     at the shared station/day grain.
-- C4: Roll up by year and precipitation class
--     and compare frequency and K/A severity.

WITH daily_animal_crashes AS (
    SELECT
        f.weather_station_key,
        f.date_key,

        SUM(f.crash_count) AS animal_crashes,

        SUM(
            CASE
                WHEN ct.kabco_severity LIKE '(K)%'
                  OR ct.kabco_severity LIKE '(A)%'
                THEN f.crash_count
                ELSE 0
            END
        ) AS severe_animal_crashes

    FROM fact_crash f

    JOIN dim_crash_type ct
        ON f.crash_type_key = ct.crash_type_key

    WHERE f.animal_involved = 1
      AND f.weather_station_key IS NOT NULL

    GROUP BY
        f.weather_station_key,
        f.date_key
),

weather_station_days AS (
    SELECT
        w.weather_station_key,
        w.date_key,
        d.year_number AS crash_year,

        CASE
            WHEN w.precipitation = 0 THEN 'Dry'
            WHEN w.precipitation > 0 THEN 'Wet'
        END AS precipitation_class

    FROM fact_daily_weather w

    JOIN dim_date d
        ON w.date_key = d.date_key

    JOIN weather_station_coverage cov
        ON w.weather_station_key =
           cov.weather_station_key

    WHERE d.year_number BETWEEN 2021 AND 2025
      AND w.precipitation IS NOT NULL
      AND w.precipitation >= 0
      AND cov.coverage_percent >= 50
)

SELECT
    w.crash_year,
    w.precipitation_class,

    COUNT(*) AS observed_station_days,

    SUM(
        COALESCE(a.animal_crashes, 0)
    ) AS total_animal_crashes,

    ROUND(
        100.0 *
        SUM(COALESCE(a.animal_crashes, 0)) /
        NULLIF(COUNT(*), 0),
        2
    ) AS animal_crashes_per_100_station_days,

    SUM(
        COALESCE(a.severe_animal_crashes, 0)
    ) AS severe_animal_crashes,

    ROUND(
        100.0 *
        SUM(COALESCE(a.severe_animal_crashes, 0)) /
        NULLIF(
            SUM(COALESCE(a.animal_crashes, 0)),
            0
        ),
        3
    ) AS severe_animal_percent

FROM weather_station_days w

LEFT JOIN daily_animal_crashes a
    ON w.weather_station_key = a.weather_station_key
   AND w.date_key = a.date_key

GROUP BY
    w.crash_year,
    w.precipitation_class

ORDER BY
    w.crash_year,
    w.precipitation_class;


-- ============================================
-- QUERY 3C: BUSINESS INFERENCE
-- ============================================

-- STUDY PERIOD: 2021-2025

-- FINDING 1:
-- Animal-related crash frequency per 100
-- observed station-days was higher on dry
-- station-days in all five years.

-- This contrasts with Query 3A, where
-- overall crashes per 100 station-days
-- were higher for wet station-days.

-- FINDING 2:
-- Animal-related crashes with usable
-- precipitation observations:
-- Dry: 51,601
-- Wet: 17,953
-- Total: 69,554

-- FINDING 3:
-- Fatal/serious-injury animal crashes:
-- Dry: 231 (approximately 0.448%)
-- Wet:  69 (approximately 0.384%)

-- Severity differences were not consistent
-- across individual years.

-- BUSINESS INTERPRETATION:
-- Animal-related collisions show a different
-- wet/dry frequency pattern from the overall
-- crash population. Transportation safety
-- analysis should distinguish collision
-- types rather than assuming precipitation
-- affects all crashes similarly.

-- LIMITATIONS:
-- Only crashes linked to eligible station-days
-- with known precipitation were included.
-- Station-day frequencies are not
-- traffic-exposure-adjusted risk estimates.
-- Daily precipitation cannot establish
-- weather at the exact crash time.
-- No causal relationship is established.
