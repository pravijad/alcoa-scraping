-- 03_security.sql
-- UTC everywhere, and a least-privilege service user for load_to_snowflake.py.

-- Account-wide default time zone (Legible: no time zone ambiguity)
USE ROLE ACCOUNTADMIN;
ALTER ACCOUNT SET TIMEZONE = 'UTC';

-- Loader role: read + insert only. No UPDATE, DELETE or TRUNCATE,
-- so loaded records can be added but never changed (Original).
USE ROLE USERADMIN;
CREATE ROLE IF NOT EXISTS ALCOA_LOADER
  COMMENT = 'Python loader: read + insert only, no update/delete';

USE ROLE SECURITYADMIN;
GRANT ROLE ALCOA_LOADER TO ROLE SYSADMIN;

USE ROLE SYSADMIN;
GRANT USAGE ON WAREHOUSE SCRAPER_WH        TO ROLE ALCOA_LOADER;
GRANT USAGE ON DATABASE  ALCOA_DB          TO ROLE ALCOA_LOADER;
GRANT USAGE ON SCHEMA    ALCOA_DB.SCRAPING TO ROLE ALCOA_LOADER;
GRANT SELECT, INSERT ON ALL TABLES IN SCHEMA ALCOA_DB.SCRAPING TO ROLE ALCOA_LOADER;

-- Service user for the script: no password, key-pair login only
USE ROLE USERADMIN;
CREATE USER IF NOT EXISTS ALCOA_LOADER_SVC
  TYPE = SERVICE
  DEFAULT_ROLE = ALCOA_LOADER
  DEFAULT_WAREHOUSE = SCRAPER_WH
  DEFAULT_NAMESPACE = ALCOA_DB.SCRAPING
  COMMENT = 'Used by load_to_snowflake.py';

USE ROLE SECURITYADMIN;
GRANT ROLE ALCOA_LOADER TO USER ALCOA_LOADER_SVC;

-- Register the public key (generate the pair locally; the private key never leaves your machine):
--   openssl genrsa 2048 | openssl pkcs8 -topk8 -inform PEM -out alcoa_loader.p8 -nocrypt
--   openssl rsa -in alcoa_loader.p8 -pubout -out alcoa_loader.pub
-- ALTER USER ALCOA_LOADER_SVC SET RSA_PUBLIC_KEY = '<contents of alcoa_loader.pub, one line, no header/footer>';
