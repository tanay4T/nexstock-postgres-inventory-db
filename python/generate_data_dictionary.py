"""
Day 8: Auto-generate docs/data_dictionary.md from PostgreSQL COMMENT ON TABLE/COLUMN metadata.
Supports both psycopg (v3) and psycopg2.
"""

from __future__ import annotations

import os
from collections import defaultdict
from pathlib import Path

try:
    import psycopg

    def connect_db(dsn: str):
        return psycopg.connect(dsn)
except ImportError:
    import psycopg2  # type: ignore

    def connect_db(dsn: str):
        return psycopg2.connect(dsn)

DSN = os.getenv(
    "NEXSTOCK_DSN",
    "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock",
)

OUT_PATH = Path(__file__).resolve().parent.parent / "docs" / "data_dictionary.md"

QUERY = """
SELECT
  c.table_schema,
  c.table_name,
  obj_description((c.table_schema || '.' || c.table_name)::regclass, 'pg_class') AS table_desc,
  c.column_name,
  c.data_type,
  c.udt_schema,
  c.udt_name,
  c.is_nullable,
  c.column_default,
  col_description((c.table_schema || '.' || c.table_name)::regclass, c.ordinal_position) AS col_desc
FROM information_schema.columns c
JOIN pg_class cls
  ON cls.relname = c.table_name
JOIN pg_namespace ns
  ON ns.oid = cls.relnamespace AND ns.nspname = c.table_schema
WHERE c.table_schema IN ('core', 'audit', 'staging', 'analytics')
  AND cls.relispartition = FALSE
ORDER BY c.table_schema, c.table_name, c.ordinal_position;
"""


def main() -> None:
    grouped: dict[tuple[str, str], dict] = defaultdict(lambda: {"desc": None, "cols": []})

    conn = connect_db(DSN)
    try:
        with conn.cursor() as cur:
            cur.execute(QUERY)
            for row in cur.fetchall():
                schema, table, tdesc, col, dtype, udt_schema, udt_name, nullable, default, cdesc = row
                key = (schema, table)
                if tdesc:
                    grouped[key]["desc"] = tdesc
                pretty_type = f"{udt_schema}.{udt_name}" if dtype == "USER-DEFINED" else dtype.upper()
                if dtype == "USER-DEFINED" and udt_name == "money_inr":
                    pretty_type = "core.money_inr (NUMERIC(12,2))"
                grouped[key]["cols"].append(
                    (col, pretty_type, nullable, default or "—", cdesc or "")
                )
    finally:
        conn.close()

    lines = [
        "# NexStock Auto-Generated Data Dictionary",
        "",
        "> Generated directly from PostgreSQL `information_schema.columns` and `COMMENT ON TABLE/COLUMN` metadata (`python/generate_data_dictionary.py`).",
        "",
    ]

    for (schema, table), meta in grouped.items():
        lines.append(f"## `{schema}.{table}`")
        if meta["desc"]:
            lines.append(f"\n{meta['desc']}\n")
        lines.append("| Column | Type | Nullable | Default | Description |")
        lines.append("| --- | --- | --- | --- | --- |")
        for col, ptype, nullable, default, cdesc in meta["cols"]:
            safe_def = str(default).replace("|", "\\|")
            safe_desc = str(cdesc).replace("|", "\\|")
            lines.append(f"| `{col}` | `{ptype}` | {nullable} | `{safe_def}` | {safe_desc} |")
        lines.append("")

    OUT_PATH.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {OUT_PATH} ({len(grouped)} tables documented).")


if __name__ == "__main__":
    main()
