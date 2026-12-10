"""
Load one ALCOA scraping run into Snowflake.

Step 4c: run record + books + rejected rows, in one transaction,
after an integrity check.

Usage:  python3 load_to_snowflake.py runs/20261117T215507Z
"""

import csv
import hashlib
import json
import sys
from pathlib import Path

import snowflake.connector

BOOK_COLUMNS = [
    "title", "price_gbp", "rating", "in_stock", "product_url",
    "source_url", "scraped_at_utc", "raw_html_file", "raw_html_sha256",
    "scraper_version", "run_id",
]


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def scraper_name(manifest: dict) -> str:
    """'books.csv' in the manifest -> 'books'."""
    data_files = [name for name in manifest["output_files"] if name != "rejected.csv"]
    return Path(data_files[0]).stem


def files_not_matching_manifest(run_dir: Path, manifest: dict) -> list[str]:
    """Re-hash each output file and compare with the manifest (Original / Accurate)."""
    return [
        name for name, expected in manifest["output_files"].items()
        if sha256_file(run_dir / name) != expected
    ]


def read_csv(path: Path) -> list[dict]:
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def load_run_record(cur, manifest: dict, manifest_text: str) -> None:
    cur.execute(
        """
        INSERT INTO SCRAPE_RUNS (
            RUN_ID, SCRAPER_NAME, SCRAPER_VERSION, SOURCE,
            STARTED_UTC, FINISHED_UTC,
            PAGES_FETCHED, RECORDS_ACCEPTED, RECORDS_REJECTED,
            ERRORS, OUTPUT_FILES, MANIFEST_RAW
        )
        SELECT %s, %s, %s, %s,
               TO_TIMESTAMP_TZ(%s), TO_TIMESTAMP_TZ(%s),
               %s, %s, %s,
               PARSE_JSON(%s), PARSE_JSON(%s), PARSE_JSON(%s)
        """,
        (
            manifest["run_id"],
            scraper_name(manifest),
            manifest["scraper_version"],
            manifest["source"],
            manifest["started_utc"],
            manifest["finished_utc"],
            manifest["pages_fetched"],
            manifest["records_accepted"],
            manifest["records_rejected"],
            json.dumps(manifest["errors"]),
            json.dumps(manifest["output_files"]),
            manifest_text,
        ),
    )


def load_books(cur, rows: list[dict]) -> int:
    columns = ", ".join(c.upper() for c in BOOK_COLUMNS)
    placeholders = ", ".join(["%s"] * len(BOOK_COLUMNS))
    sql = f"INSERT INTO BOOKS ({columns}) VALUES ({placeholders})"

    params = []
    for row in rows:
        values = dict(row)
        values["in_stock"] = row["in_stock"] == "True"   # CSV text -> real boolean
        params.append(tuple(values[c] for c in BOOK_COLUMNS))

    cur.executemany(sql, params)   # one call, many rows
    return len(params)


def load_rejected(cur, rows: list[dict]) -> int:
    """Rejected rows are stored exactly as written: every value stays text (Original)."""
    if not rows:            # a clean run has a header-only rejected.csv
        return 0
    columns = BOOK_COLUMNS + ["rejection_reason"]
    column_sql = ", ".join(c.upper() for c in columns)
    placeholders = ", ".join(["%s"] * len(columns))
    sql = f"INSERT INTO BOOKS_REJECTED ({column_sql}) VALUES ({placeholders})"
    cur.executemany(sql, [tuple(row[c] for c in columns) for row in rows])
    return len(rows)


def main(run_dir: Path) -> int:
    manifest_text = (run_dir / "manifest.json").read_text(encoding="utf-8")
    manifest = json.loads(manifest_text)
    run_id = manifest["run_id"]

    if scraper_name(manifest) != "books":
        print(f"Run {run_id} is from the '{scraper_name(manifest)}' scraper; "
              "only books runs are supported so far.")
        return 1

    # 1. Integrity check BEFORE anything touches Snowflake
    changed = files_not_matching_manifest(run_dir, manifest)
    if changed:
        print(f"REFUSING TO LOAD {run_id}: these files no longer match the manifest: "
              + ", ".join(changed))
        return 1

    books = read_csv(run_dir / "books.csv")
    if len(books) != manifest["records_accepted"]:
        print(f"REFUSING TO LOAD {run_id}: books.csv has {len(books)} rows, "
              f"manifest says {manifest['records_accepted']}")
        return 1

    rejected = read_csv(run_dir / "rejected.csv")
    if len(rejected) != manifest["records_rejected"]:
        print(f"REFUSING TO LOAD {run_id}: rejected.csv has {len(rejected)} rows, "
              f"manifest says {manifest['records_rejected']}")
        return 1

    # 2. Load everything in ONE transaction
    conn = snowflake.connector.connect(connection_name="alcoa_loader", autocommit=False)
    cur = conn.cursor()
    try:
        cur.execute("SELECT COUNT(*) FROM SCRAPE_RUNS WHERE RUN_ID = %s", (run_id,))
        if cur.fetchone()[0] > 0:
            print(f"Run {run_id} is already loaded - nothing to do.")
            return 0

        load_run_record(cur, manifest, manifest_text)
        n_books = load_books(cur, books)
        n_rejected = load_rejected(cur, rejected)

        conn.commit()   # everything becomes visible at once
        print(f"Loaded run {run_id}: run record + {n_books} books "
              f"+ {n_rejected} rejected (committed)")
    except Exception:
        conn.rollback()  # undo everything from this run
        print(f"Load of {run_id} FAILED - rolled back, nothing was saved.")
        raise
    finally:
        cur.close()
        conn.close()
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(Path(sys.argv[1])))