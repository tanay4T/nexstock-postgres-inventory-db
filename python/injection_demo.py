"""
Day 23: SQL Injection Demonstration & Defence-in-Depth.

Runs ONLY against scratch table lab.demo_products (never mutates core tables).
Demonstrates:
  1. Unsafe f-string SQL vs safe parameterized queries (%s)
  2. Tautology ('OR 1=1'), UNION cross-table leak (core.customers), and stacked query (DROP TABLE)
  3. Safe dynamic identifier quoting via psycopg.sql.Identifier
  4. Defence in depth: running the UNION payload as low-privilege analyst_asha after Day 24 RBAC
"""

from __future__ import annotations

import os
from dotenv import load_dotenv
import psycopg
from psycopg import sql

load_dotenv()
DSN = os.getenv("DATABASE_URL", "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock")


def unsafe_lookup(conn: psycopg.Connection, name: str):
    return conn.execute(
        f"SELECT product_id, name FROM lab.demo_products WHERE name = '{name}'"
    ).fetchall()


def safe_lookup(conn: psycopg.Connection, name: str):
    return conn.execute(
        "SELECT product_id, name FROM lab.demo_products WHERE name = %s",
        (name,),
    ).fetchall()


def safe_dynamic_column(conn: psycopg.Connection, table_name: str, col_name: str, limit: int = 3):
    stmt = sql.SQL("SELECT {} FROM {} ORDER BY 1 LIMIT %s").format(
        sql.Identifier(col_name),
        sql.Identifier("lab", table_name),
    )
    return conn.execute(stmt, (limit,)).fetchall()


def main() -> None:
    with psycopg.connect(DSN) as conn:
        conn.execute("CREATE SCHEMA IF NOT EXISTS lab;")
        conn.execute("DROP TABLE IF EXISTS lab.demo_products, lab.demo_products_drop_victim;")
        conn.execute(
            "CREATE TABLE lab.demo_products AS "
            "SELECT product_id, name FROM core.products ORDER BY product_id LIMIT 5;"
        )
        conn.execute("CREATE TABLE lab.demo_products_drop_victim (id INT);")
        conn.commit()

        payloads = [
            ("Normal", "Amul Taaza Fresh Milk 500ml"),
            ("Tautology", "x' OR '1'='1"),
            ("UNION PII leak", "x' UNION SELECT customer_id, email FROM core.customers LIMIT 3 --"),
        ]

        for label, payload in payloads:
            u_res = unsafe_lookup(conn, payload)
            s_res = safe_lookup(conn, payload)
            print(f"[{label}] unsafe rows={len(u_res)} sample={u_res[:2]} | safe rows={len(s_res)}")

        # Stacked query demonstration on disposable scratch table
        stacked = "x'; DROP TABLE lab.demo_products_drop_victim; --"
        unsafe_lookup(conn, stacked)
        conn.commit()
        exists_after = conn.execute("SELECT to_regclass('lab.demo_products_drop_victim');").fetchone()[0]
        print(f"[Stacked DROP] table exists after unsafe call: {exists_after} (expected None)")

        # Safe sql.Identifier example
        dyn_rows = safe_dynamic_column(conn, "demo_products", "name", 3)
        print(f"[sql.Identifier] safe dynamic query returned {len(dyn_rows)} rows")

        # Defence-in-depth check if analyst_asha exists (Day 24)
        if conn.execute("SELECT 1 FROM pg_roles WHERE rolname = 'analyst_asha'").fetchone():
            analyst_pwd = os.getenv("NX_ANALYST_ASHA_PWD")
            if analyst_pwd:
                a_dsn = f"postgresql://analyst_asha:{analyst_pwd}@localhost:5432/nexstock"
                try:
                    with psycopg.connect(a_dsn) as aconn:
                        aconn.execute("SELECT product_id, name FROM lab.demo_products WHERE name = 'x' UNION SELECT customer_id, email FROM core.customers LIMIT 1 --'").fetchall()
                except psycopg.errors.InsufficientPrivilege as exc:
                    print(f"[Defence in depth as analyst_asha] UNION blocked: {exc.diag.message_primary}")

        conn.execute("DROP TABLE IF EXISTS lab.demo_products, lab.demo_products_drop_victim;")
        conn.commit()


if __name__ == "__main__":
    main()
