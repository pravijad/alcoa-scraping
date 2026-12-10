-- 02_tables.sql
-- One table per kind of record in a run folder, linked by RUN_ID.
-- Note: Snowflake records PRIMARY KEY / FOREIGN KEY but does not enforce them;
-- only NOT NULL is enforced. The loader and RUN_CHECKS cover the rest.

USE ROLE SYSADMIN;
USE WAREHOUSE SCRAPER_WH;
USE SCHEMA ALCOA_DB.SCRAPING;

-- One row per scraper run (from manifest.json)
CREATE TABLE IF NOT EXISTS SCRAPE_RUNS (
    RUN_ID            VARCHAR(16)   NOT NULL,
    SCRAPER_NAME      VARCHAR       NOT NULL,
    SCRAPER_VERSION   VARCHAR       NOT NULL,
    SOURCE            VARCHAR,
    STARTED_UTC       TIMESTAMP_TZ,
    FINISHED_UTC      TIMESTAMP_TZ,
    PAGES_FETCHED     NUMBER,
    RECORDS_ACCEPTED  NUMBER,
    RECORDS_REJECTED  NUMBER,
    ERRORS            VARIANT,
    OUTPUT_FILES      VARIANT,      -- file name -> SHA-256 (the manifest hashes)
    MANIFEST_RAW      VARIANT,      -- the whole manifest, untouched
    LOADED_AT         TIMESTAMP_TZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_SCRAPE_RUNS PRIMARY KEY (RUN_ID)
);

-- One row per accepted book (from books.csv)
CREATE TABLE IF NOT EXISTS BOOKS (
    TITLE             VARCHAR       NOT NULL,
    PRICE_GBP         NUMBER(10,2)  NOT NULL,
    RATING            NUMBER(1)     NOT NULL,
    IN_STOCK          BOOLEAN       NOT NULL,
    PRODUCT_URL       VARCHAR       NOT NULL,
    SOURCE_URL        VARCHAR       NOT NULL,
    SCRAPED_AT_UTC    TIMESTAMP_TZ  NOT NULL,
    RAW_HTML_FILE     VARCHAR       NOT NULL,
    RAW_HTML_SHA256   VARCHAR(64)   NOT NULL,
    SCRAPER_VERSION   VARCHAR       NOT NULL,
    RUN_ID            VARCHAR(16)   NOT NULL,
    LOADED_AT         TIMESTAMP_TZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT FK_BOOKS_RUN FOREIGN KEY (RUN_ID) REFERENCES SCRAPE_RUNS (RUN_ID)
);

-- One row per rejected book (from rejected.csv): all text, stored exactly as scraped
CREATE TABLE IF NOT EXISTS BOOKS_REJECTED (
    TITLE             VARCHAR,
    PRICE_GBP         VARCHAR,
    RATING            VARCHAR,
    IN_STOCK          VARCHAR,
    PRODUCT_URL       VARCHAR,
    SOURCE_URL        VARCHAR,
    SCRAPED_AT_UTC    VARCHAR,
    RAW_HTML_FILE     VARCHAR,
    RAW_HTML_SHA256   VARCHAR,
    SCRAPER_VERSION   VARCHAR,
    RUN_ID            VARCHAR(16)  NOT NULL,
    REJECTION_REASON  VARCHAR,
    LOADED_AT         TIMESTAMP_TZ DEFAULT CURRENT_TIMESTAMP()
);
