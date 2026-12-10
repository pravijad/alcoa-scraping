-- 01_setup.sql
-- Compute, database and schema for the ALCOA scraping warehouse.

USE ROLE SYSADMIN;

-- Smallest warehouse; stops after 60 idle seconds so it only costs while working
CREATE WAREHOUSE IF NOT EXISTS SCRAPER_WH
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

CREATE DATABASE IF NOT EXISTS ALCOA_DB;
CREATE SCHEMA IF NOT EXISTS ALCOA_DB.SCRAPING;
