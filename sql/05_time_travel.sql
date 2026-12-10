-- 05_time_travel.sql
-- Tamper evidence: keep 90 days of history, and show how to investigate
-- and undo a change to a stored record.
-- Requires Enterprise edition for retention above 1 day.

USE ROLE SYSADMIN;
USE WAREHOUSE SCRAPER_WH;
USE SCHEMA ALCOA_DB.SCRAPING;

-- Keep every earlier version of the data for 90 days (Enduring)
ALTER TABLE SCRAPE_RUNS    SET DATA_RETENTION_TIME_IN_DAYS = 90;
ALTER TABLE BOOKS          SET DATA_RETENTION_TIME_IN_DAYS = 90;
ALTER TABLE BOOKS_REJECTED SET DATA_RETENTION_TIME_IN_DAYS = 90;

-- ---------------------------------------------------------------------------
-- Investigating a suspected change (run these by hand when needed)
-- ---------------------------------------------------------------------------

-- 1. Who changed SCRAPE_RUNS, when, and with which role? (Attributable)
--    INFORMATION_SCHEMA covers the last 7 days instantly;
--    SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY covers 365 days (up to ~45 min delay).
SELECT QUERY_ID, START_TIME, USER_NAME, ROLE_NAME, QUERY_TEXT
FROM TABLE(ALCOA_DB.INFORMATION_SCHEMA.QUERY_HISTORY())
WHERE QUERY_TEXT ILIKE 'UPDATE SCRAPE_RUNS%'
   OR QUERY_TEXT ILIKE 'DELETE FROM SCRAPE_RUNS%'
ORDER BY START_TIME DESC;

-- 2. What did the record look like just before that change? (Original)
-- SELECT RUN_ID, OUTPUT_FILES:"books.csv"::STRING AS BOOKS_CSV_HASH
-- FROM SCRAPE_RUNS BEFORE(STATEMENT => '<query id from step 1>');

-- 3. Restore it. The restore is itself recorded in query history.
-- UPDATE SCRAPE_RUNS t
-- SET OUTPUT_FILES = original.OUTPUT_FILES
-- FROM (SELECT RUN_ID, OUTPUT_FILES
--       FROM SCRAPE_RUNS BEFORE(STATEMENT => '<query id from step 1>')) original
-- WHERE t.RUN_ID = original.RUN_ID;

-- A dropped table can be recovered the same way:  UNDROP TABLE <name>;
