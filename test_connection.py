"""Step 3 check: can the loader connect, and is it limited the way we designed?"""

import snowflake.connector
from snowflake.connector.errors import ProgrammingError

conn = snowflake.connector.connect(connection_name="alcoa_loader")
cur = conn.cursor()

cur.execute("""
    SELECT CURRENT_USER(), CURRENT_ROLE(), CURRENT_WAREHOUSE(),
           CURRENT_DATABASE(), CURRENT_SCHEMA()
""")
user, role, wh, db, schema = cur.fetchone()
print(f"Connected as {user} using role {role}")
print(f"Warehouse {wh}, location {db}.{schema}")

cur.execute("SELECT COUNT(*) FROM BOOKS")
print(f"BOOKS has {cur.fetchone()[0]} rows - SELECT works")

try:
    cur.execute("DELETE FROM BOOKS")
    print("WARNING: DELETE was allowed - check the grants!")
except ProgrammingError as e:
    print(f"DELETE blocked as designed: {e.msg}")

cur.close()
conn.close()