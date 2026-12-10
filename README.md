# alcoa-scraping

Python web scrapers built on **ALCOA+ data integrity principles**. Every record they collect can be traced to its source, the original pages are preserved with SHA-256 fingerprints, and an independent verifier proves that nothing has changed since the run.

Runs can then be loaded into **Snowflake**, which keeps a copy of every hash that the people editing the files cannot change, so even a run whose data and manifest were both rewritten is caught. See [Loading into Snowflake](#loading-into-snowflake).

The targets are two sites built for scraping practice. The sites are just practice material; the point of the project is the integrity layer, which carries over unchanged to any scraping pipeline whose output has to stand up to review.

## The scrapers

| Scraper | Site | Collects | Run size |
|---|---|---|---|
| `alcoa_scraper.py` | [quotes.toscrape.com](https://quotes.toscrape.com) | Quote, author, tags | 10 pages, 100 records |
| `books_scraper.py` | [books.toscrape.com](https://books.toscrape.com) | Title, price, rating, stock status, product URL | 50 pages, 1,000 records |

Both share the same integrity layer: raw page capture, hashing, validation, logging and a run manifest. Only the parsing and validation rules are specific to each site, which shows how the ALCOA+ structure carries over from one source to the next.

## What is ALCOA+?

ALCOA+ is a set of data integrity principles from regulated industries such as pharmaceuticals and clinical research, where regulators expect records to be trustworthy and auditable. It asks that data be **A**ttributable, **L**egible, **C**ontemporaneous, **O**riginal and **A**ccurate, plus **C**omplete, **C**onsistent, **E**nduring and **A**vailable.

## How each principle is implemented

| Principle | In this project |
|---|---|
| Attributable | Every row carries its `source_url`, `run_id` and `scraper_version` |
| Legible | Clean CSV with clear column names, ISO 8601 UTC timestamps, a readable log |
| Contemporaneous | `scraped_at_utc` is recorded at the moment each page is fetched |
| Original | Raw HTML is saved untouched, with a SHA-256 hash stored on every row. Source text is recorded exactly as published, including its own typos |
| Accurate | Each record is validated; failures go to `rejected.csv` with a reason, never silently dropped |
| Complete | Errors are logged, failed runs are kept, and the manifest counts pages, accepted and rejected rows |
| Consistent | Same columns and process every run; library versions pinned in `requirements.txt` |
| Enduring | Each run writes to its own folder on disk |
| Available | `manifest.json` indexes the run, and `verify_run.py` lets anyone check it independently |

## Quick start

Requires Python 3.10 or newer.

```bash
python3 -m venv venv
source venv/bin/activate          # Windows: venv\Scripts\activate
pip install -r requirements.txt

python3 alcoa_scraper.py          # quotes: about 15 seconds
python3 books_scraper.py          # books: about 1 minute
```

Each scraper checks `robots.txt` first and waits one second between requests.

## What a run produces

```
runs/20261117T215507Z/
├── books.csv         # the data (quotes.csv for the quotes scraper), with provenance on every row
├── rejected.csv      # records that failed validation, with reasons
├── raw_html/         # the original pages, exactly as captured
│   ├── page_001.html
│   └── ...
├── scrape.log        # audit trail of every action and error
└── manifest.json     # run summary: counts, timings, output file hashes
```

The run ID is a UTC timestamp, which avoids time zone ambiguity in records.

## The books scraper in detail

The books site has a few realistic puzzles, each handled explicitly:

| Challenge | Handling |
|---|---|
| Long titles are cut short on screen (`A Light in the ...`) | The full title is read from the link's `title` attribute |
| Prices include a currency sign (`£51.77`) | The sign is stripped and the value stored as `price_gbp` |
| Ratings appear only as a CSS class (`star-rating Three`) | The class word is mapped to a number from 1 to 5 |
| Pagination and product links are relative, and their form changes after page 1 (`catalogue/page-2.html`, then `page-3.html`) | Every link is resolved against the current page with `urljoin` |

Validation rejects any record with a missing title, a price that isn't a positive number, a rating outside 1 to 5, an unknown stock status or a missing product URL. An out-of-stock book is valid data, not an error.

## Verifying a run

```bash
python3 verify_run.py runs/20261117T215507Z
```

The verifier works with runs from either scraper. It reads the data file's name from the manifest, re-hashes every output file and raw page, compares them with the hashes recorded during the run, and checks the row counts against the manifest. It exits with a non-zero code on failure, so it can gate an automated pipeline.

### Tampering demonstration

Change a single letter in a data file (for example `Albert Einstein` to `Albert Einstien` in a quotes run), save, and run the verifier:

```
CHANGED  quotes.csv
OK       rejected.csv
OK       runs/20261115T224333Z/raw_html/page_001.html
...
INTEGRITY CHECK FAILED:
 - quotes.csv has changed since the run
```

The raw pages still pass, so the untouched originals remain available to compare against. Undo the edit and the check passes again, because the file is byte-for-byte identical to what the scraper wrote.

Note that the hashes are only as trustworthy as the manifest that stores them: someone able to edit both the data and the manifest could defeat this check. To close that gap, a run's hashes are also stored in Snowflake, where the people editing the files cannot change them, and `verify_against_snowflake.py` checks the files against that copy instead. See [Tamper evidence](#tamper-evidence).

## Loading into Snowflake

`load_to_snowflake.py` loads a books run into a Snowflake warehouse (quotes runs are not supported yet), and the files in `sql/` build that warehouse from scratch. The warehouse adds three things the files on disk cannot provide: a copy of every hash that the people editing the files cannot change, a history of every change that nobody can erase, and checks that run on the loaded data at any time.

### What's in the warehouse

| Table | One row per | From |
|---|---|---|
| `SCRAPE_RUNS` | run, including its manifest hashes | `manifest.json` |
| `BOOKS` | accepted book, with its provenance columns | `books.csv` |
| `BOOKS_REJECTED` | rejected book, every value kept as text, exactly as scraped | `rejected.csv` |

All three link through `run_id`, so any book can be traced back to its run, its page, its raw HTML hash and the code version that produced it.

### Setup

Run the SQL files in order in Snowsight:

| File | What it does |
|---|---|
| `sql/01_setup.sql` | Creates an extra-small warehouse that suspends after 60 idle seconds, plus the database and schema |
| `sql/02_tables.sql` | Creates the three tables |
| `sql/03_security.sql` | Sets the account time zone to UTC and creates a loader role and a service user |
| `sql/04_checks.sql` | Creates the `RUN_CHECKS` reconciliation view |
| `sql/05_time_travel.sql` | Keeps 90 days of history (Enterprise edition) and documents how to investigate a change |

The loader logs in as a **service user with no password**, using a key pair. Its role, `ALCOA_LOADER`, can `SELECT` and `INSERT` but not `UPDATE` or `DELETE`, so loaded records can be added but never changed.

Generate the key pair outside the repository and register the public key (see `sql/03_security.sql`). Then describe the connection in `~/.snowflake/connections.toml`, also outside the repository:

```toml
[alcoa_loader]
account          = "<org>-<account>"
user             = "ALCOA_LOADER_SVC"
authenticator    = "SNOWFLAKE_JWT"
private_key_file = "/path/to/alcoa_loader.p8"
role             = "ALCOA_LOADER"
warehouse        = "SCRAPER_WH"
database         = "ALCOA_DB"
schema           = "SCRAPING"
```

Run `chmod 600` on both the key and this file. The code refers only to `connection_name="alcoa_loader"`, so no account details or credentials ever appear in the repository. `python3 test_connection.py` confirms that the login works, and that a `DELETE` is refused.

### Loading a run

```bash
python3 load_to_snowflake.py runs/20261117T215507Z
```

The loader:

1. **Checks integrity before connecting.** It hashes the files again and compares them with the manifest, and checks the row counts. A tampered run is refused before it reaches Snowflake.
2. **Loads in one transaction.** The run record, books and rejected rows are committed together or not at all, so a failure never leaves a half-loaded run.
3. **Is idempotent.** Snowflake does not enforce primary keys, so the loader checks whether the run is already loaded and does nothing if it is.

### Reconciliation

```sql
SELECT * FROM RUN_CHECKS WHERE STATUS = 'FAIL';   -- expect no rows
```

For every run, the view compares the warehouse with the manifest: accepted and rejected row counts, page count, duplicate products, invalid prices or ratings, and the format of the hashes. The checks were tested on a zero-copy clone of the schema. Duplicating one book in the clone made two checks fail, and the real data was not touched.

### Tamper evidence

`verify_run.py` trusts the local manifest. If someone changes a price in `books.csv` and writes the file's new hash into `manifest.json`, it still reports the run as verified. `verify_against_snowflake.py` trusts the copy in Snowflake instead:

![Same attack, two verifiers: verify_run.py is fooled, verify_against_snowflake.py catches it](docs/verifier_comparison.png)

```bash
python3 verify_against_snowflake.py runs/20261117T215507Z
```

Against that same attack, it reports:

```
CHANGED  manifest.json
CHANGED  books.csv
OK       rejected.csv
OK       raw_html/ (50 pages, 0 changed)

INTEGRITY CHECK FAILED (against Snowflake):
 - manifest.json differs from the copy stored in Snowflake
 - books.csv does not match the hash stored in Snowflake
```

The copy in Snowflake is protected in three layers:

| Who | Can they change the stored hashes? |
|---|---|
| Someone who can edit the files on disk | No: they have no access to Snowflake |
| The loader | No: its role cannot `UPDATE` or `DELETE` |
| A Snowflake administrator | Yes, but the change is visible and can be undone. Query history records who changed what and when, and nobody can edit it. **Time Travel** keeps the earlier version for 90 days, readable with `BEFORE(STATEMENT => '<query id>')` |

That makes the stored record **tamper-evident**. An administrator can still make a change, but cannot hide it.

### ALCOA+ in the warehouse

| Principle | In Snowflake |
|---|---|
| Attributable | `run_id` links every row to its run, and query history records the user and role behind every statement |
| Legible | The account runs in UTC, and every timestamp column keeps its time zone |
| Contemporaneous | `LOADED_AT` records when each row arrived, alongside `scraped_at_utc` |
| Original | `MANIFEST_RAW` stores the manifest exactly as written, the loader cannot change loaded rows, and rejected values are kept as text |
| Accurate | Files are hashed again before loading, and `RUN_CHECKS` checks the values again after loading |
| Complete | Row and page counts are reconciled with the manifest, and loads are all or nothing |
| Consistent | All five SQL files rebuild the warehouse, and the connector version is pinned |
| Enduring | 90-day Time Travel, followed by Snowflake's Fail-safe |
| Available | Anyone with read access can query `RUN_CHECKS` or run `verify_against_snowflake.py` |

## Versioning

Each scraper has its own `SCRAPER_VERSION`, bumped whenever its extraction logic changes, and each version is committed to Git. Since every row records the version that produced it, any record can be traced to the exact code and, through `requirements.txt`, the exact libraries behind it. If extraction turns out to be wrong, the fix is a new version re-run against the saved raw HTML; earlier outputs are never edited.

| Scraper | Version | Change |
|---|---|---|
| books | 1.0.0 | Initial release |
| quotes | 1.0.1 | `robots.txt` fetched with `requests`, fixing certificate errors on macOS python.org installs |
| quotes | 1.0.0 | Initial release |

## Responsible scraping

The scrapers identify themselves with a descriptive User-Agent, respect `robots.txt`, wait between requests and stop after a fixed page limit. Before adapting them to another site, check for an official API and read the site's terms of service.

## Notes

`runs/` and `venv/` are excluded by `.gitignore`. Scraped data belongs in durable, backed-up storage rather than a code repository, and the environment can be rebuilt from `requirements.txt`.

Snowflake credentials never enter the repository: the private key and `connections.toml` live in `~/.snowflake/`, readable only by their owner.
