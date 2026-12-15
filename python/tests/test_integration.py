"""
Phase 6 Integration, Concurrency, Security, Procedure-COMMIT, and Oversell Pytest Suite.
All tests execute against the isolated throwaway clone database (conftest.test_dsn).
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from datetime import date
import json
import pathlib
import sys
import threading

import psycopg

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "python"))

import injection_demo  # noqa: E402


def test_etl_exit_code_2_above_reject_threshold(tmp_path: pathlib.Path, run_etl_cli):
    dirty_src = ROOT / "data" / "raw" / "products_dirty.csv"
    if not dirty_src.exists():
        import make_dirty_data  # noqa: PLC0415

        make_dirty_data.main()

    csv_copy = tmp_path / "dirty_threshold.csv"
    csv_copy.write_text(dirty_src.read_text(encoding="utf-8"), encoding="utf-8")

    # 190 / 290 = 65.5% rejects -> exceeds max-reject-pct 10 -> exit code 2
    res = run_etl_cli("load", "products", str(csv_copy), "--force", "--max-reject-pct", "10")
    assert res.returncode == 2


def test_dq_cli_passes_on_clean_clone(run_etl_cli):
    res = run_etl_cli("dq")
    assert res.returncode == 0, res.stderr


def test_dq_cli_fails_on_critical_rule(test_dsn: str, run_etl_cli):
    with psycopg.connect(test_dsn) as conn:
        bad_cust_id = conn.execute(
            "INSERT INTO core.customers (full_name, phone, email, city) "
            "VALUES ('   ', '+919000009999', 'dq.fail@nexstock.in', 'Mumbai') RETURNING customer_id"
        ).fetchone()[0]
        conn.commit()

    try:
        res = run_etl_cli("dq")
        assert res.returncode == 1
        assert "CRITICAL DQ FAILURE" in res.stderr + res.stdout
    finally:
        with psycopg.connect(test_dsn) as conn:
            conn.execute("DELETE FROM core.customers WHERE customer_id = %s", (bad_cust_id,))
            conn.commit()


def test_injection_unsafe_leaks_and_safe_blocks(test_dsn: str):
    with psycopg.connect(test_dsn) as conn:
        conn.execute("CREATE SCHEMA IF NOT EXISTS lab;")
        conn.execute("DROP TABLE IF EXISTS lab.demo_products;")
        conn.execute(
            "CREATE TABLE lab.demo_products AS "
            "SELECT product_id, name FROM core.products ORDER BY product_id LIMIT 5;"
        )
        conn.commit()

        tautology = "x' OR '1'='1"
        union_leak = "x' UNION SELECT customer_id, email FROM core.customers LIMIT 3 --"

        assert len(injection_demo.unsafe_lookup(conn, tautology)) == 5
        assert len(injection_demo.safe_lookup(conn, tautology)) == 0
        assert len(injection_demo.unsafe_lookup(conn, union_leak)) == 3
        assert len(injection_demo.safe_lookup(conn, union_leak)) == 0

        conn.execute("DROP TABLE IF EXISTS lab.demo_products;")
        conn.commit()


def test_chunked_write_off_expired_real_commits(test_dsn: str):
    """Proves CALL core.write_off_expired(2) issues real COMMITs outside transaction blocks."""
    with psycopg.connect(test_dsn, autocommit=True) as conn:
        pids = [
            r[0]
            for r in conn.execute("SELECT product_id FROM core.products ORDER BY product_id LIMIT 3").fetchall()
        ]
        wh_id = conn.execute(
            "SELECT warehouse_id FROM core.warehouses WHERE warehouse_type = 'DARK_STORE' ORDER BY warehouse_id LIMIT 1"
        ).fetchone()[0]

        batch_ids = []
        for idx, pid in enumerate(pids):
            bid = conn.execute(
                """
                INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
                VALUES (%s, %s, CURRENT_DATE - 5, CURRENT_DATE + 1, 10.00)
                RETURNING batch_id
                """,
                (pid, f"TEST-EXP-COMMIT-{idx}"),
            ).fetchone()[0]
            batch_ids.append((pid, bid))
            conn.execute(
                """
                INSERT INTO core.stock_movements (
                  warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at
                )
                VALUES (%s, %s, %s, 'PURCHASE_RECEIPT', 4, 'TEST', now())
                """,
                (wh_id, pid, bid),
            )

        # Call with chunk size 2 on >= 3 expiring batches so COMMIT triggers mid-loop
        conn.execute("CALL core.write_off_expired(2);")

        for pid, bid in batch_ids:
            rem = conn.execute(
                "SELECT quantity FROM core.stock_levels WHERE warehouse_id = %s AND product_id = %s AND batch_id = %s",
                (wh_id, pid, bid),
            ).fetchone()[0]
            assert rem == 0


def test_no_oversell_40_threads_15_units(test_dsn: str):
    """40 concurrent buyers race for 15 fixture units -> exactly 15 succeed, 0 negative stock."""
    with psycopg.connect(test_dsn, autocommit=True) as conn:
        conn.execute("TRUNCATE tests.fixture_ids;")
        # Re-use clean SKU prefix for repeated runs if needed by rolling back or creating isolated stock:
        has_test_milk = conn.execute("SELECT product_id FROM core.products WHERE sku = 'TEST-MILK'").fetchone()
        if not has_test_milk:
            conn.execute("SELECT tests.load_fixture()")
        pid, wh, cust = (
            conn.execute("SELECT tests.fx(%s)", (k,)).fetchone()[0]
            for k in ("p_milk", "wh_a", "cust")
        )

    num_buyers = 40
    barrier = threading.Barrier(num_buyers)
    payload = json.dumps([{"product_id": pid, "qty": 1}])

    def buy(_: int):
        with psycopg.connect(test_dsn, autocommit=True) as conn:
            barrier.wait()
            return conn.execute(
                "SELECT core.try_place_order(%s, %s, %s::jsonb)",
                (cust, wh, payload),
            ).fetchone()[0]

    with ThreadPoolExecutor(max_workers=num_buyers) as pool:
        results = list(pool.map(buy, range(num_buyers)))

    assert sum(r is not None for r in results) == 15
    with psycopg.connect(test_dsn) as conn:
        rem = conn.execute(
            "SELECT COALESCE(SUM(quantity), 0) FROM core.stock_levels WHERE warehouse_id = %s AND product_id = %s",
            (wh, pid),
        ).fetchone()[0]
        neg = conn.execute("SELECT COUNT(*) FROM core.stock_levels WHERE quantity < 0").fetchone()[0]
        assert rem == 0
        assert neg == 0


def test_skip_locked_concurrent_pickers(test_dsn: str):
    """3 concurrent picker threads claim disjoint batches of PLACED orders via SKIP LOCKED."""
    with psycopg.connect(test_dsn, autocommit=True) as conn:
        wh_id = conn.execute(
            "SELECT warehouse_id FROM core.warehouses WHERE warehouse_type = 'DARK_STORE' ORDER BY warehouse_id LIMIT 1"
        ).fetchone()[0]
        cust_id, addr_id = conn.execute(
            "SELECT customer_id, address_id FROM core.addresses WHERE nearest_warehouse_id = %s LIMIT 1",
            (wh_id,),
        ).fetchone()
        for i in range(9):
            conn.execute(
                """
                INSERT INTO core.orders (order_number, customer_id, address_id, warehouse_id, status, total_amount)
                VALUES (%s, %s, %s, %s, 'PLACED', 100.00)
                """,
                (f"ORD-SKIPLOCK-{i}", cust_id, addr_id, wh_id),
            )

    barrier = threading.Barrier(3)

    def claim(_: int) -> list[int]:
        with psycopg.connect(test_dsn) as conn:
            barrier.wait()
            rows = conn.execute(
                """
                UPDATE core.orders
                SET status = 'PACKED'
                WHERE order_id IN (
                  SELECT order_id
                  FROM core.orders
                  WHERE warehouse_id = %s
                    AND status = 'PLACED'
                    AND order_number LIKE 'ORD-SKIPLOCK-%%'
                  ORDER BY order_id
                  LIMIT 3
                  FOR UPDATE SKIP LOCKED
                )
                RETURNING order_id
                """,
                (wh_id,),
            ).fetchall()
            conn.commit()
            return [r[0] for r in rows]

    with ThreadPoolExecutor(max_workers=3) as pool:
        claimed = list(pool.map(claim, range(3)))

    all_ids = [oid for batch in claimed for oid in batch]
    assert len(all_ids) == 9
    assert len(set(all_ids)) == 9


def test_ensure_partitions_creates_future_months(test_dsn: str):
    with psycopg.connect(test_dsn, autocommit=True) as conn:
        created_first = conn.execute(
            "SELECT core.ensure_partitions(%s, 2)", (date(2030, 1, 1),)
        ).fetchone()[0]
        created_second = conn.execute(
            "SELECT core.ensure_partitions(%s, 2)", (date(2030, 1, 1),)
        ).fetchone()[0]
        assert created_first == 2
        assert created_second == 0
