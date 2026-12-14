"""
Days 19 & 20: Live Two-Session & Multi-Thread PostgreSQL Concurrency Verification.

Demonstrates and asserts:
  Day 19:
    1. MVCC ctid/xmin/xmax versioning on UPDATE
    2. READ COMMITTED non-repeatable & phantom reads
    3. READ UNCOMMITTED behaves as READ COMMITTED (zero dirty reads)
    4. REPEATABLE READ blocks non-repeatable/phantom reads; lost update vs atomic update vs 40001
    5. Write skew at REPEATABLE READ vs SERIALIZABLE 40001
    6. 20-thread SERIALIZABLE retry loop preserving sum >= 1 invariant
  Day 20:
    1. Blocking lock inspection (pg_blocking_pids) & NOWAIT failure (55P03)
    2. 3-thread FOR UPDATE SKIP LOCKED picker queue (disjoint order IDs)
    3. Advisory locks (pg_try_advisory_lock / pg_advisory_xact_lock)
    4. Deadlock reproduction (40P01) on lab.stock_demo and place_order_unordered vs ordered place_order
    5. 50-thread oversell test (20 units -> exactly 20 succeed, 30 fail, 0 stock, 100% ledger reconciliation)
"""

from __future__ import annotations

import os
import random
import threading
import time
import psycopg2
from psycopg2 import extensions

DSN = os.getenv(
    "NEXSTOCK_DSN",
    "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock",
)


def conn_iso(iso_level: int | None = None):
    c = psycopg2.connect(DSN)
    if iso_level is not None:
        c.set_isolation_level(iso_level)
    return c


def setup_lab_table() -> None:
    with conn_iso() as c:
        with c.cursor() as cur:
            cur.execute("DROP TABLE IF EXISTS lab.stock_demo;")
            cur.execute("CREATE TABLE lab.stock_demo (id INT PRIMARY KEY, qty INT NOT NULL);")
            cur.execute("INSERT INTO lab.stock_demo VALUES (1, 10), (2, 1), (3, 1);")
        c.commit()


def day19_demos() -> None:
    print("\n=== DAY 19: MVCC & ISOLATION DEMOS ===")
    setup_lab_table()

    # Demo 1: MVCC internals
    with conn_iso() as c, c.cursor() as cur:
        cur.execute("SELECT ctid, xmin, xmax, id, qty FROM lab.stock_demo WHERE id = 1;")
        before = cur.fetchone()
        cur.execute("UPDATE lab.stock_demo SET qty = qty - 1 WHERE id = 1;")
        c.commit()
        cur.execute("SELECT ctid, xmin, xmax, id, qty FROM lab.stock_demo WHERE id = 1;")
        after = cur.fetchone()
    print(f"Demo 1 (MVCC): before={before} -> after={after}")
    assert before[0] != after[0] and before[1] != after[1]

    # Demo 2: READ COMMITTED non-repeatable read + phantom
    setup_lab_table()
    s1 = conn_iso(extensions.ISOLATION_LEVEL_READ_COMMITTED)
    s2 = conn_iso(extensions.ISOLATION_LEVEL_READ_COMMITTED)
    c1, c2 = s1.cursor(), s2.cursor()
    c1.execute("SELECT qty FROM lab.stock_demo WHERE id = 1;")
    r1 = c1.fetchone()[0]
    c1.execute("SELECT COUNT(*) FROM lab.stock_demo;")
    cnt1 = c1.fetchone()[0]

    c2.execute("UPDATE lab.stock_demo SET qty = 4 WHERE id = 1;")
    c2.execute("INSERT INTO lab.stock_demo VALUES (4, 99);")
    s2.commit()

    c1.execute("SELECT qty FROM lab.stock_demo WHERE id = 1;")
    r2 = c1.fetchone()[0]
    c1.execute("SELECT COUNT(*) FROM lab.stock_demo;")
    cnt2 = c1.fetchone()[0]
    s1.rollback()
    s1.close(); s2.close()
    print(f"Demo 2 (READ COMMITTED): non-repeatable {r1}->{r2}, phantom count {cnt1}->{cnt2}")
    assert r1 == 10 and r2 == 4 and cnt1 == 3 and cnt2 == 4

    # Demo 3: READ UNCOMMITTED behaves as READ COMMITTED (no dirty read)
    setup_lab_table()
    s1 = conn_iso(extensions.ISOLATION_LEVEL_READ_COMMITTED)
    s2 = conn_iso(extensions.ISOLATION_LEVEL_READ_UNCOMMITTED)
    c1, c2 = s1.cursor(), s2.cursor()
    c1.execute("UPDATE lab.stock_demo SET qty = 999 WHERE id = 1;")  # uncommitted
    c2.execute("SELECT qty FROM lab.stock_demo WHERE id = 1;")
    seen = c2.fetchone()[0]
    s1.rollback(); s2.rollback()
    s1.close(); s2.close()
    print(f"Demo 3 (No dirty read under READ UNCOMMITTED): S2 saw {seen} (expected 10)")
    assert seen == 10

    # Demo 4: REPEATABLE READ blocks phantom & concurrent update -> 40001
    setup_lab_table()
    s1 = conn_iso(extensions.ISOLATION_LEVEL_REPEATABLE_READ)
    s2 = conn_iso(extensions.ISOLATION_LEVEL_REPEATABLE_READ)
    c1, c2 = s1.cursor(), s2.cursor()
    c1.execute("SELECT qty FROM lab.stock_demo WHERE id = 1;")
    rr1 = c1.fetchone()[0]
    c2.execute("UPDATE lab.stock_demo SET qty = 5 WHERE id = 1;")
    c2.execute("INSERT INTO lab.stock_demo VALUES (4, 50);")
    s2.commit()
    c1.execute("SELECT qty FROM lab.stock_demo WHERE id = 1;")
    rr2 = c1.fetchone()[0]
    c1.execute("SELECT COUNT(*) FROM lab.stock_demo;")
    rr_cnt = c1.fetchone()[0]
    rr_40001 = False
    try:
        c1.execute("UPDATE lab.stock_demo SET qty = qty - 1 WHERE id = 1;")
    except psycopg2.errors.SerializationFailure:
        rr_40001 = True
        s1.rollback()
    s1.close(); s2.close()
    print(f"Demo 4 (REPEATABLE READ): stable read {rr1}=={rr2}, phantom blocked cnt={rr_cnt}, concurrent update 40001={rr_40001}")
    assert rr1 == rr2 == 10 and rr_cnt == 3 and rr_40001

    # Demo 5: Write skew at REPEATABLE READ vs SERIALIZABLE
    setup_lab_table()
    s1 = conn_iso(extensions.ISOLATION_LEVEL_REPEATABLE_READ)
    s2 = conn_iso(extensions.ISOLATION_LEVEL_REPEATABLE_READ)
    c1, c2 = s1.cursor(), s2.cursor()
    c1.execute("SELECT SUM(qty) FROM lab.stock_demo WHERE id IN (2, 3);")
    _ = c1.fetchone()[0]
    c2.execute("SELECT SUM(qty) FROM lab.stock_demo WHERE id IN (2, 3);")
    _ = c2.fetchone()[0]
    c1.execute("UPDATE lab.stock_demo SET qty = 0 WHERE id = 2;")
    c2.execute("UPDATE lab.stock_demo SET qty = 0 WHERE id = 3;")
    s1.commit(); s2.commit()
    s1.close(); s2.close()
    with conn_iso() as c, c.cursor() as cur:
        cur.execute("SELECT SUM(qty) FROM lab.stock_demo WHERE id IN (2, 3);")
        skew_sum = cur.fetchone()[0]
    print(f"Demo 5a (Write skew under REPEATABLE READ): invariant broken, sum={skew_sum}")
    assert skew_sum == 0

    setup_lab_table()
    s1 = conn_iso(extensions.ISOLATION_LEVEL_SERIALIZABLE)
    s2 = conn_iso(extensions.ISOLATION_LEVEL_SERIALIZABLE)
    c1, c2 = s1.cursor(), s2.cursor()
    c1.execute("SELECT SUM(qty) FROM lab.stock_demo WHERE id IN (2, 3);")
    _ = c1.fetchone()[0]
    c2.execute("SELECT SUM(qty) FROM lab.stock_demo WHERE id IN (2, 3);")
    _ = c2.fetchone()[0]
    c1.execute("UPDATE lab.stock_demo SET qty = 0 WHERE id = 2;")
    c2.execute("UPDATE lab.stock_demo SET qty = 0 WHERE id = 3;")
    s1.commit()
    ser_40001 = False
    try:
        s2.commit()
    except psycopg2.errors.SerializationFailure:
        ser_40001 = True
        s2.rollback()
    s1.close(); s2.close()
    print(f"Demo 5b (SERIALIZABLE prevents write skew): 40001 raised={ser_40001}")
    assert ser_40001

    # Demo 6: 20-thread SERIALIZABLE retry loop preserving sum >= 1
    with conn_iso() as c, c.cursor() as cur:
        cur.execute("UPDATE lab.stock_demo SET qty = 5 WHERE id IN (2, 3);")
        c.commit()

    retry_count = 0
    retry_lock = threading.Lock()
    barrier = threading.Barrier(20)

    def worker(idx: int) -> None:
        nonlocal retry_count
        barrier.wait()
        target_id = 2 if idx % 2 == 0 else 3
        for attempt in range(12):
            c = conn_iso(extensions.ISOLATION_LEVEL_SERIALIZABLE)
            try:
                with c.cursor() as cur:
                    cur.execute("SELECT SUM(qty) FROM lab.stock_demo WHERE id IN (2, 3);")
                    total = cur.fetchone()[0]
                    if total >= 2:
                        cur.execute("UPDATE lab.stock_demo SET qty = qty - 1 WHERE id = %s AND qty > 0;", (target_id,))
                c.commit()
                c.close()
                return
            except (psycopg2.errors.SerializationFailure, psycopg2.errors.DeadlockDetected):
                c.rollback()
                c.close()
                with retry_lock:
                    retry_count += 1
                time.sleep(random.uniform(0.005, 0.02 * (attempt + 1)))
        raise RuntimeError("Exceeded max retries")

    threads = [threading.Thread(target=worker, args=(i,)) for i in range(20)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()

    with conn_iso() as c, c.cursor() as cur:
        cur.execute("SELECT SUM(qty) FROM lab.stock_demo WHERE id IN (2, 3);")
        final_sum = cur.fetchone()[0]
    print(f"Demo 6 (20-thread SERIALIZABLE retry): final_sum={final_sum} (>= 1), total_retries={retry_count}")
    assert final_sum >= 1


def day20_demos() -> None:
    print("\n=== DAY 20: LOCKS, SKIP LOCKED, DEADLOCK & OVERSELL TEST ===")

    # 1. Blocking lock & NOWAIT
    s1 = conn_iso()
    s2 = conn_iso()
    c1, c2 = s1.cursor(), s2.cursor()
    c1.execute("SELECT qty FROM lab.stock_demo WHERE id = 1 FOR UPDATE;")
    nowait_blocked = False
    try:
        c2.execute("SELECT qty FROM lab.stock_demo WHERE id = 1 FOR UPDATE NOWAIT;")
    except psycopg2.errors.LockNotAvailable:
        nowait_blocked = True
        s2.rollback()
    s1.rollback()
    s1.close(); s2.close()
    print(f"Demo 1 (NOWAIT lock contention): 55P03 raised={nowait_blocked}")
    assert nowait_blocked

    # 2. SKIP LOCKED picker queue (3 concurrent workers claiming PLACED orders inside rollback-safe staging)
    # Insert 15 temporary PLACED orders on warehouse 3, claim with 3 threads, then clean up
    with conn_iso() as c, c.cursor() as cur:
        cur.execute("SELECT customer_id, address_id FROM core.orders WHERE warehouse_id = 3 LIMIT 1;")
        cid, aid = cur.fetchone()
        temp_oids = []
        for k in range(15):
            cur.execute(
                """
                INSERT INTO core.orders (order_number, customer_id, address_id, warehouse_id, status, total_amount, placed_at)
                VALUES (%s, %s, %s, 3, 'PLACED', 100.00, now() - (%s || ' seconds')::interval)
                RETURNING order_id;
                """,
                (f"ORD-SKIP-TEST-{k}", cid, aid, k),
            )
            temp_oids.append(cur.fetchone()[0])
        c.commit()

    claimed: list[list[int]] = [[], [], []]
    b_pick = threading.Barrier(3)

    def picker(slot: int) -> None:
        b_pick.wait()
        with conn_iso() as c, c.cursor() as cur:
            cur.execute(
                """
                UPDATE core.orders SET status = 'PACKED'
                WHERE order_id IN (
                  SELECT order_id FROM core.orders
                  WHERE warehouse_id = 3 AND status = 'PLACED' AND order_number LIKE 'ORD-SKIP-TEST-%'
                  ORDER BY placed_at
                  LIMIT 5
                  FOR UPDATE SKIP LOCKED
                )
                RETURNING order_id;
                """
            )
            claimed[slot] = [r[0] for r in cur.fetchall()]
            c.commit()

    pts = [threading.Thread(target=picker, args=(i,)) for i in range(3)]
    for t in pts:
        t.start()
    for t in pts:
        t.join()

    flat_claimed = [oid for sub in claimed for oid in sub]
    print(f"Demo 2 (SKIP LOCKED 3 pickers): counts={[len(s) for s in claimed]}, unique_total={len(set(flat_claimed))}")
    assert len(flat_claimed) == 15 and len(set(flat_claimed)) == 15

    with conn_iso() as c, c.cursor() as cur:
        cur.execute("DELETE FROM core.orders WHERE order_id = ANY(%s);", (temp_oids,))
        cur.execute("DELETE FROM audit.change_log WHERE table_name = 'core.orders' AND (new_data->>'order_number') LIKE 'ORD-SKIP-TEST-%';")
        c.commit()

    # 3. Advisory lock
    s1 = conn_iso()
    s2 = conn_iso()
    c1, c2 = s1.cursor(), s2.cursor()
    c1.execute("SELECT pg_try_advisory_lock(hashtext('reorder_job'));")
    got1 = c1.fetchone()[0]
    c2.execute("SELECT pg_try_advisory_lock(hashtext('reorder_job'));")
    got2 = c2.fetchone()[0]
    c1.execute("SELECT pg_advisory_unlock(hashtext('reorder_job'));")
    s1.close(); s2.close()
    print(f"Demo 3 (Advisory lock): session1={got1}, session2={got2}")
    assert got1 is True and got2 is False

    # 4. Deadlock reproduction (40P01) on lab.stock_demo
    setup_lab_table()
    dl_detected = False
    b_dl = threading.Barrier(2)

    def dl_worker(first_id: int, second_id: int) -> None:
        nonlocal dl_detected
        c = conn_iso()
        try:
            with c.cursor() as cur:
                cur.execute("UPDATE lab.stock_demo SET qty = qty WHERE id = %s;", (first_id,))
                b_dl.wait()
                cur.execute("UPDATE lab.stock_demo SET qty = qty WHERE id = %s;", (second_id,))
            c.commit()
        except psycopg2.errors.DeadlockDetected:
            dl_detected = True
            c.rollback()
        finally:
            c.close()

    t1 = threading.Thread(target=dl_worker, args=(2, 3))
    t2 = threading.Thread(target=dl_worker, args=(3, 2))
    t1.start(); t2.start(); t1.join(); t2.join()
    print(f"Demo 4a (Deadlock reproduction): 40P01 detected={dl_detected}")
    assert dl_detected

    # 4b. place_order_unordered vs ordered place_order
    with conn_iso() as c, c.cursor() as cur:
        cur.execute(
            """
            CREATE OR REPLACE FUNCTION core.place_order_unordered(
              p_customer_id INT, p_warehouse_id INT, p_items JSONB
            ) RETURNS BIGINT LANGUAGE plpgsql AS $$
            DECLARE v_item RECORD; v_dummy INT;
            BEGIN
              FOR v_item IN
                SELECT (e->>'product_id')::INT AS product_id
                FROM jsonb_array_elements(p_items) e
              LOOP
                SELECT quantity INTO v_dummy
                FROM core.stock_levels
                WHERE warehouse_id = p_warehouse_id AND product_id = v_item.product_id
                FOR UPDATE;
                PERFORM pg_sleep(0.25);
              END LOOP;
              RETURN 1;
            END $$;
            """
        )
        c.commit()

    # Pick two products stocked in warehouse 2
    with conn_iso() as c, c.cursor() as cur:
        cur.execute("SELECT DISTINCT product_id FROM core.stock_levels WHERE warehouse_id = 2 AND quantity > 5 ORDER BY 1 LIMIT 2;")
        pa, pb = [r[0] for r in cur.fetchall()]

    unord_dl = False
    def unord_call(items_json: str) -> None:
        nonlocal unord_dl
        c = conn_iso()
        try:
            with c.cursor() as cur:
                cur.execute("SELECT core.place_order_unordered(1, 2, %s::jsonb);", (items_json,))
            c.commit()
        except psycopg2.errors.DeadlockDetected:
            unord_dl = True
            c.rollback()
        finally:
            c.close()

    ua = threading.Thread(target=unord_call, args=(f'[{{"product_id":{pa},"qty":1}},{{"product_id":{pb},"qty":1}}]',))
    ub = threading.Thread(target=unord_call, args=(f'[{{"product_id":{pb},"qty":1}},{{"product_id":{pa},"qty":1}}]',))
    ua.start(); ub.start(); ua.join(); ub.join()

    with conn_iso() as c, c.cursor() as cur:
        cur.execute("DROP FUNCTION IF EXISTS core.place_order_unordered(INT, INT, JSONB);")
        c.commit()
    print(f"Demo 4b (Unordered place_order deadlock): 40P01 detected={unord_dl}")
    assert unord_dl

    # 5. 50-Thread Oversell Test (20 units seeded -> 50 concurrent try_place_order calls)
    with conn_iso() as c, c.cursor() as cur:
        cur.execute("SELECT category_id FROM core.categories WHERE is_leaf = TRUE LIMIT 1;")
        cat_id = cur.fetchone()[0]
        cur.execute("SELECT brand_id FROM core.brands LIMIT 1;")
        brand_id = cur.fetchone()[0]
        cur.execute(
            """
            INSERT INTO core.products (sku, name, category_id, brand_id, unit_of_measure)
            VALUES ('NX-OVERSELL-TEST', 'Concurrency Oversell Test SKU', %s, %s, '1pc')
            RETURNING product_id;
            """,
            (cat_id, brand_id),
        )
        test_pid = cur.fetchone()[0]
        cur.execute(
            """
            INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
            VALUES (%s, 45.00, 50.00, now() - INTERVAL '1 day', NULL, TRUE);
            """,
            (test_pid,),
        )
        cur.execute(
            """
            INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
            VALUES (%s, 'OVS-B1', CURRENT_DATE - 1, CURRENT_DATE + 30, 30.00)
            RETURNING batch_id;
            """,
            (test_pid,),
        )
        test_bid = cur.fetchone()[0]
        cur.execute(
            """
            INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
            VALUES (2, %s, %s, 'PURCHASE_RECEIPT', 20, 'OVERSELL_TEST', now());
            """,
            (test_pid, test_bid),
        )
        c.commit()

    results: list[int | None] = [None] * 50
    b50 = threading.Barrier(50)

    def buy_one(idx: int) -> None:
        b50.wait()
        with conn_iso() as c, c.cursor() as cur:
            cur.execute(
                "SELECT core.try_place_order(%s, 2, %s::jsonb);",
                (idx + 1, f'[{{"product_id":{test_pid},"qty":1}}]'),
            )
            results[idx] = cur.fetchone()[0]
            c.commit()

    b_threads = [threading.Thread(target=buy_one, args=(i,)) for i in range(50)]
    for t in b_threads:
        t.start()
    for t in b_threads:
        t.join()

    succeeded = [r for r in results if r is not None]
    failed = [r for r in results if r is None]

    with conn_iso() as c, c.cursor() as cur:
        cur.execute("SELECT COALESCE(SUM(quantity), 0) FROM core.stock_levels WHERE warehouse_id = 2 AND product_id = %s;", (test_pid,))
        rem_stock = cur.fetchone()[0]
        cur.execute("SELECT COALESCE(SUM(quantity), 0) FROM core.stock_movements WHERE warehouse_id = 2 AND product_id = %s;", (test_pid,))
        ledger_sum = cur.fetchone()[0]

        # Clean up oversell test rows so seeded dataset stays clean
        cur.execute("DELETE FROM core.order_items WHERE product_id = %s;", (test_pid,))
        cur.execute("DELETE FROM core.orders WHERE order_id = ANY(%s);", (succeeded,))
        cur.execute("DELETE FROM audit.order_failures WHERE requested_items::text LIKE %s;", (f'%"product_id":{test_pid}%',))
        cur.execute("DELETE FROM core.stock_levels WHERE product_id = %s;", (test_pid,))
        cur.execute("DELETE FROM core.stock_movements WHERE product_id = %s;", (test_pid,))
        cur.execute("DELETE FROM core.batches WHERE product_id = %s;", (test_pid,))
        cur.execute("DELETE FROM core.product_prices WHERE product_id = %s;", (test_pid,))
        cur.execute("DELETE FROM core.products WHERE product_id = %s;", (test_pid,))
        cur.execute("DELETE FROM audit.change_log WHERE (new_data->>'sku') = 'NX-OVERSELL-TEST' OR (old_data->>'sku') = 'NX-OVERSELL-TEST';")
        c.commit()

    print(
        f"Demo 5 (50-thread oversell test): succeeded={len(succeeded)}, failed={len(failed)}, "
        f"rem_stock={rem_stock}, ledger_sum={ledger_sum}"
    )
    assert len(succeeded) == 20 and len(failed) == 30 and rem_stock == 0 and ledger_sum == 0


if __name__ == "__main__":
    day19_demos()
    day20_demos()
    print("\nALL DAY 19 & DAY 20 CONCURRENCY DEMOS PASSED!")
