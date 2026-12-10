"""
Verify a scraping run against the copy of its hashes stored in Snowflake.

verify_run.py trusts the local manifest.json. Anyone who can edit the data can
edit the manifest too, recompute the hash, and pass that check. This verifier
instead trusts SCRAPE_RUNS in Snowflake: written once by the loader, which
cannot UPDATE or DELETE, with every later change kept by Time Travel.

Checks:
  1. The local manifest.json is identical to the one loaded into Snowflake
  2. Each output file still matches the hash stored in Snowflake
  3. Each raw HTML page still matches the hash stored in Snowflake

Usage:  python3 verify_against_snowflake.py runs/20261117T215507Z
Exit code 0 = all checks passed, 1 = a check failed.
"""

import hashlib
import json
import sys
from pathlib import Path

import snowflake.connector


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main(run_dir: Path) -> int:
    local_manifest = json.loads((run_dir / "manifest.json").read_text(encoding="utf-8"))
    run_id = local_manifest["run_id"]
    problems = []

    conn = snowflake.connector.connect(connection_name="alcoa_loader")
    cur = conn.cursor()
    try:
        cur.execute(
            "SELECT OUTPUT_FILES, MANIFEST_RAW FROM SCRAPE_RUNS WHERE RUN_ID = %s",
            (run_id,),
        )
        row = cur.fetchone()
        if row is None:
            print(f"Run {run_id} is not in Snowflake - nothing to verify against.")
            return 1
        stored_hashes = json.loads(row[0])
        stored_manifest = json.loads(row[1])

        cur.execute(
            "SELECT DISTINCT RAW_HTML_FILE, RAW_HTML_SHA256 FROM BOOKS WHERE RUN_ID = %s",
            (run_id,),
        )
        stored_pages = cur.fetchall()
    finally:
        cur.close()
        conn.close()

    print(f"Verifying {run_dir} against Snowflake (run {run_id})\n")

    # 1. Local manifest vs the manifest Snowflake received at load time
    if local_manifest == stored_manifest:
        print(f"{'OK':8} manifest.json")
    else:
        print(f"{'CHANGED':8} manifest.json")
        problems.append("manifest.json differs from the copy stored in Snowflake")

    # 2. Output files vs Snowflake's hashes (not the local manifest's)
    for name, expected in stored_hashes.items():
        path = run_dir / name
        ok = path.exists() and sha256_file(path) == expected
        print(f"{'OK' if ok else 'CHANGED':8} {name}")
        if not ok:
            problems.append(f"{name} does not match the hash stored in Snowflake")

    # 3. Raw HTML pages vs Snowflake's hashes
    pages_changed = 0
    for raw_file, expected in stored_pages:
        path = run_dir / "raw_html" / Path(raw_file).name
        if not (path.exists() and sha256_file(path) == expected):
            pages_changed += 1
            problems.append(f"{path.name} is missing or altered")
    status = "OK" if pages_changed == 0 else "CHANGED"
    print(f"{status:8} raw_html/ ({len(stored_pages)} pages, {pages_changed} changed)")

    print()
    if problems:
        print("INTEGRITY CHECK FAILED (against Snowflake):")
        for p in problems:
            print(f" - {p}")
        return 1
    print("All files match the hashes stored in Snowflake.")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(Path(sys.argv[1])))
