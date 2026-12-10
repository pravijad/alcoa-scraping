-- 04_checks.sql
-- Reconciliation: does the warehouse still match each run's manifest?
-- Usage after any load:  SELECT * FROM RUN_CHECKS WHERE STATUS = 'FAIL';  -- expect no rows

USE ROLE SYSADMIN;
USE WAREHOUSE SCRAPER_WH;
USE SCHEMA ALCOA_DB.SCRAPING;

CREATE OR REPLACE VIEW RUN_CHECKS AS
WITH books_per_run AS (
    SELECT RUN_ID,
           COUNT(*)                                     AS N_ROWS,
           COUNT(DISTINCT SOURCE_URL)                   AS N_PAGES,
           COUNT(*) - COUNT(DISTINCT PRODUCT_URL)       AS N_DUPLICATES,
           COUNT_IF(PRICE_GBP <= 0
                    OR RATING NOT BETWEEN 1 AND 5)      AS N_BAD_VALUES,
           COUNT_IF(NOT REGEXP_LIKE(RAW_HTML_SHA256,
                                    '[0-9a-f]{64}'))    AS N_BAD_HASHES
    FROM BOOKS
    GROUP BY RUN_ID
),
rejected_per_run AS (
    SELECT RUN_ID, COUNT(*) AS N_ROWS
    FROM BOOKS_REJECTED
    GROUP BY RUN_ID
),
checks AS (
    SELECT r.RUN_ID, 'Accepted rows match manifest' AS CHECK_NAME,
           r.RECORDS_ACCEPTED AS EXPECTED, COALESCE(b.N_ROWS, 0) AS ACTUAL
    FROM SCRAPE_RUNS r LEFT JOIN books_per_run b ON b.RUN_ID = r.RUN_ID
    UNION ALL
    SELECT r.RUN_ID, 'Rejected rows match manifest',
           r.RECORDS_REJECTED, COALESCE(x.N_ROWS, 0)
    FROM SCRAPE_RUNS r LEFT JOIN rejected_per_run x ON x.RUN_ID = r.RUN_ID
    UNION ALL
    SELECT r.RUN_ID, 'Pages match manifest',
           r.PAGES_FETCHED, COALESCE(b.N_PAGES, 0)
    FROM SCRAPE_RUNS r LEFT JOIN books_per_run b ON b.RUN_ID = r.RUN_ID
    UNION ALL
    SELECT r.RUN_ID, 'No duplicate products',
           0, COALESCE(b.N_DUPLICATES, 0)
    FROM SCRAPE_RUNS r LEFT JOIN books_per_run b ON b.RUN_ID = r.RUN_ID
    UNION ALL
    SELECT r.RUN_ID, 'No invalid prices or ratings',
           0, COALESCE(b.N_BAD_VALUES, 0)
    FROM SCRAPE_RUNS r LEFT JOIN books_per_run b ON b.RUN_ID = r.RUN_ID
    UNION ALL
    SELECT r.RUN_ID, 'All hashes are valid SHA-256',
           0, COALESCE(b.N_BAD_HASHES, 0)
    FROM SCRAPE_RUNS r LEFT JOIN books_per_run b ON b.RUN_ID = r.RUN_ID
)
SELECT RUN_ID, CHECK_NAME, EXPECTED, ACTUAL,
       IFF(EXPECTED = ACTUAL, 'PASS', 'FAIL') AS STATUS
FROM checks;

-- Books that point to a run that doesn't exist (the view can't see these). Expect 0.
SELECT COUNT(*) AS ORPHAN_BOOKS
FROM BOOKS b
WHERE NOT EXISTS (SELECT 1 FROM SCRAPE_RUNS r WHERE r.RUN_ID = b.RUN_ID);

-- Testing the checks safely: clone the schema, break the clone, check, drop it.
--   CREATE OR REPLACE SCHEMA ALCOA_DB.SCRAPING_TEST CLONE ALCOA_DB.SCRAPING;
--   INSERT INTO ALCOA_DB.SCRAPING_TEST.BOOKS SELECT * FROM ALCOA_DB.SCRAPING_TEST.BOOKS LIMIT 1;
--   SELECT * FROM ALCOA_DB.SCRAPING_TEST.RUN_CHECKS WHERE STATUS = 'FAIL';  -- expect 2 FAILs
--   DROP SCHEMA ALCOA_DB.SCRAPING_TEST;
