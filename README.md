# Georgia Traffic Crash & Weather Data Warehouse

**CSCI 7435 | Data Warehousing | Georgia Southern University**

A dimensional data warehouse integrating five years of Georgia traffic crash records with NOAA daily weather observations to investigate traffic safety patterns, animal-related collisions, and precipitation.

## Project Overview

This project began with a question about animal-related traffic crashes in southeast Georgia and evolved into a statewide analysis covering January 1, 2021, through December 31, 2025.

The warehouse was developed in MySQL 8 and uses a fact constellation architecture with two fact tables sharing date and weather station dimensions.

### Dataset

| Dataset | Records |
|---|---:|
| Georgia traffic crashes (GDOT) | 1,895,149 |
| NOAA daily weather observations | 748,578 |
| NOAA weather stations | 714 |
| Stations meeting precipitation coverage requirements | 354 |
| Crashes matched to eligible weather stations | 1,822,540 |

## Research Questions

**1. How did Georgia crash frequency and severity change geographically and over time?**

Statewide crash totals declined 5.68% between 2021 and 2025. Fulton County recorded the highest five-year crash total, with 269,567 records.

**2. Where and when are animal-related crashes concentrated?**

Of the statewide crashes, 95,752 were classified as animal-related. October and November accounted for 35.4% of those crashes, and November had the highest monthly total in every year.

**3. How are precipitation observations associated with crashes, including animal-related collisions?**

Overall crash frequency per 100 observed station-days was higher during wet station-days in every year studied. However, animal-related crashes demonstrated the opposite pattern, with higher frequencies on dry station-days.

These findings describe observational associations, not causal relationships.

## Data Warehouse Architecture

![Georgia Crash and Weather Warehouse Schema](DW_Star_Schema_Diagram.png)

The warehouse consists of two primary fact tables:

- `fact_crash`: Individual crash records with severity, time, location, and animal involvement.
- `fact_daily_weather`: Daily precipitation, temperature, and wind observations for individual weather stations.

Dimensions include date, location, crash type, roadway/weather conditions, and NOAA weather stations.

Crashes were geographically matched to the nearest weather station within 25 kilometers, requiring at least 50% precipitation observation coverage.

## Technologies and Methods

- **MySQL 8:** Staging, dimensional modeling, SQL ETL, and OLAP analysis.
- **Python:** Source-file preparation and CSV consolidation.
- **SQL:** CTEs, window functions, joins, conditional aggregation, geographic matching, and OLAP operations.
- **MySQL Workbench:** Schema modeling and query execution.
- **EXPLAIN ANALYZE:** Physical query performance measurement.

## OLAP Operations

The project demonstrates:

- Roll-up and drill-down using date and geographic hierarchies.
- Slice and multidimensional dice.
- Pivot using conditional aggregation.
- Analysis across two fact tables using shared station and date keys.

## Physical Optimization

A composite B-tree index on `(weather_station_key, date_key)` improved a measured station/date lookup from 583 milliseconds using a full table scan to 1.78 milliseconds using an index range scan.

This represents approximately a 327-fold improvement in that execution. Results may vary with query conditions and caching.

## Repository Contents

| File | Description |
|---|---|
| `schema_load.sql` | Consolidated warehouse schema and ETL draft |
| `olap_queries.sql` | Research questions and OLAP analysis |
| `quality_checks_final.sql` | Data integrity and validation queries |
| `performance_tests.sql` | Indexed versus full-scan performance comparison |

The consolidated schema and ETL script has not been independently verified against a fresh database installation.

## Data Sources

- [Georgia Department of Transportation — Crash Data Dashboard](https://crashmanual.dot.ga.gov/data)
- [NOAA National Centers for Environmental Information — Daily Summaries](https://www.ncei.noaa.gov/access/search/datasets/daily-summaries/)

Large raw datasets are not included in this repository. The analysis is limited by incomplete weather observations, the lack of traffic-exposure adjustments, and the use of daily weather observations rather than weather conditions at the exact crash time.

## Future Improvements

Future extensions could incorporate traffic-volume data, roadway-level geographic analysis, more precise weather observations, and automated cloud-based ETL pipelines.
