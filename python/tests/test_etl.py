"""
Day 21-23 Automated Pytest Suite for ETL, Reject Reconciliation, and SCD Type 2.
Run: pytest python/tests/test_etl.py -v
"""

from __future__ import annotations

import csv
import json
import os
import pathlib
import subprocess
import sys

from dotenv import load_dotenv
import psycopg
import pytest

load_dotenv()
DSN = os.getenv("DATABASE_URL", "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock")
DIRTY_CSV = pathlib.Path("data/raw/products_dirty.csv")
MANIFEST = pathlib.Path("data/raw/products_dirty.manifest.json")


def run_etl_cli(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, "python/etl.py", *args],
        capture_output=True,
        text=True,
    )


def cleanup_etl_test_products() -> None:
    with psycopg.connect(DSN) as conn:
        conn.execute(
            "DELETE FROM core.product_prices WHERE product_id IN "
            "(SELECT product_id FROM core.products WHERE sku LIKE 'NX-ETL-%' OR sku LIKE 'NX-DUP-%');"
        )
        conn.execute("DELETE FROM core.products WHERE sku LIKE 'NX-ETL-%' OR sku LIKE 'NX-DUP-%';")
        conn.execute("DELETE FROM audit.change_log WHERE (new_data->>'sku') LIKE 'NX-ETL-%' OR (old_data->>'sku') LIKE 'NX-ETL-%';")
        conn.commit()


@pytest.fixture(autouse=True)
def clean_etl_rows():
    cleanup_etl_test_products()
    yield
    cleanup_etl_test_products()


def test_dirty_load_matches_manifest_and_is_idempotent(tmp_path: pathlib.Path):
    assert DIRTY_CSV.exists() and MANIFEST.exists()
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))

    # Copy with unique suffix in temp file so sha256 check executes fresh Run 1
    csv_copy = tmp_path / "products_dirty_run.csv"
    csv_copy.write_text(DIRTY_CSV.read_text(encoding="utf-8"), encoding="utf-8")

    res1 = run_etl_cli("load", "products", str(csv_copy), "--force", "--max-reject-pct", "80")
    assert res1.returncode == 0, res1.stderr

    with psycopg.connect(DSN) as conn:
        run_id, read, ins, upd, unch, rej = conn.execute(
            "SELECT run_id, rows_read, rows_inserted, rows_updated, rows_unchanged, rows_rejected "
            "FROM audit.etl_run_log WHERE source_file = %s ORDER BY run_id DESC LIMIT 1",
            (str(csv_copy),),
        ).fetchone()
        assert read == manifest["total_rows"]
        assert ins == manifest["expected_valid_loaded"]
        assert upd == 0
        assert unch == 0
        assert rej == manifest["expected_rejected_total"]

        reasons = dict(
            conn.execute(
                "SELECT reason, COUNT(*) FROM audit.rejected_rows WHERE run_id = %s GROUP BY 1",
                (run_id,),
            ).fetchall()
        )
        assert reasons == manifest["expected_rejects_by_reason"]

    # Run 2 without --force skips via SHA-256
    res_skip = run_etl_cli("load", "products", str(csv_copy), "--max-reject-pct", "80")
    assert res_skip.returncode == 0
    assert "Skipping" in res_skip.stderr + res_skip.stdout

    # Run 3 with --force: inserted = 0, updated = 0, unchanged = 100
    res2 = run_etl_cli("load", "products", str(csv_copy), "--force", "--max-reject-pct", "80")
    assert res2.returncode == 0
    with psycopg.connect(DSN) as conn:
        _, ins2, upd2, unch2, rej2 = conn.execute(
            "SELECT rows_read, rows_inserted, rows_updated, rows_unchanged, rows_rejected "
            "FROM audit.etl_run_log WHERE source_file = %s ORDER BY run_id DESC LIMIT 1",
            (str(csv_copy),),
        ).fetchone()
        assert (ins2, upd2, unch2, rej2) == (0, 0, 100, 190)

    # Modify 3 product names and reload -> updated must equal 3
    with csv_copy.open(newline="", encoding="utf-8") as f:
        all_rows = list(csv.reader(f))
    changed = 0
    for row in all_rows[1:]:
        if len(row) == 7 and row[0].strip().lower().startswith("nx-etl-") and "Older Duplicate" not in row[1]:
            row[1] = row[1].strip() + " Updated"
            changed += 1
            if changed == 3:
                break
    with csv_copy.open("w", newline="", encoding="utf-8") as f:
        csv.writer(f).writerows(all_rows)

    res3 = run_etl_cli("load", "products", str(csv_copy), "--force", "--max-reject-pct", "80")
    assert res3.returncode == 0
    with psycopg.connect(DSN) as conn:
        ins3, upd3, unch3 = conn.execute(
            "SELECT rows_inserted, rows_updated, rows_unchanged "
            "FROM audit.etl_run_log WHERE source_file = %s ORDER BY run_id DESC LIMIT 1",
            (str(csv_copy),),
        ).fetchone()
        assert (ins3, upd3, unch3) == (0, 3, 97)


def test_5000_duplicate_skus_dedupe_without_crash(tmp_path: pathlib.Path):
    dup_file = tmp_path / "dups_5000.csv"
    with dup_file.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["sku", "name", "brand", "category_path", "mrp", "selling_price", "reorder_level"])
        for i in range(5000):
            w.writerow(["NX-DUP-0001", f"Amul Dup Item {i}", "Amul", "Dairy & Bakery > Fresh Dairy > Milk - Regular", "100", "90", "20"])

    res = run_etl_cli("load", "products", str(dup_file), "--force", "--max-reject-pct", "100")
    assert res.returncode == 0, res.stderr
    with psycopg.connect(DSN) as conn:
        ins, rej = conn.execute(
            "SELECT rows_inserted, rows_rejected FROM audit.etl_run_log WHERE source_file = %s ORDER BY run_id DESC LIMIT 1",
            (str(dup_file),),
        ).fetchone()
        assert ins == 1 and rej == 4999


def test_bad_header_records_failed_run(tmp_path: pathlib.Path):
    bad_file = tmp_path / "bad_header.csv"
    bad_file.write_text("wrong_col,name\nX,Y\n", encoding="utf-8")
    res = run_etl_cli("load", "products", str(bad_file), "--force")
    assert res.returncode == 1
    with psycopg.connect(DSN) as conn:
        status, err = conn.execute(
            "SELECT status, error_message FROM audit.etl_run_log WHERE source_file = %s ORDER BY run_id DESC LIMIT 1",
            (str(bad_file),),
        ).fetchone()
        assert status == "FAILED" and "Unexpected header" in err


def test_scd2_price_and_supplier_history():
    with psycopg.connect(DSN) as conn:
        # Pick product 1 inside rollback-safe transaction check
        with conn.transaction():
            cur = conn.cursor()
            cur.execute("SAVEPOINT sp_scd;")
            cur.execute("SELECT mrp, selling_price FROM core.product_prices WHERE product_id = 1 AND valid_to IS NULL;")
            orig_mrp, orig_sell = cur.fetchone()

            # Calling with exact same values returns FALSE
            same = cur.execute("SELECT core.set_product_price(1, %s, %s);", (orig_mrp, orig_sell)).fetchone()[0]
            assert same is False

            # Three distinct price changes -> 3 new versions + original
            before_cnt = cur.execute("SELECT COUNT(*) FROM core.product_prices WHERE product_id = 1;").fetchone()[0]
            assert cur.execute("SELECT core.set_product_price(1, %s, %s);", (orig_mrp + 10, orig_sell + 1)).fetchone()[0] is True
            assert cur.execute("SELECT core.set_product_price(1, %s, %s);", (orig_mrp + 10, orig_sell + 2)).fetchone()[0] is True
            assert cur.execute("SELECT core.set_product_price(1, %s, %s);", (orig_mrp + 10, orig_sell + 3)).fetchone()[0] is True
            after_cnt = cur.execute("SELECT COUNT(*) FROM core.product_prices WHERE product_id = 1;").fetchone()[0]
            cur_cnt = cur.execute("SELECT COUNT(*) FROM core.product_prices WHERE product_id = 1 AND valid_to IS NULL;").fetchone()[0]
            assert after_cnt == before_cnt + 3 and cur_cnt == 1

            # Supplier history: changing updated_at creates NO row; changing name creates 1 row
            s_before = cur.execute("SELECT COUNT(*) FROM core.supplier_history WHERE supplier_id = 1;").fetchone()[0]
            cur.execute("UPDATE core.suppliers SET updated_at = now() WHERE supplier_id = 1;")
            s_mid = cur.execute("SELECT COUNT(*) FROM core.supplier_history WHERE supplier_id = 1;").fetchone()[0]
            assert s_mid == s_before
            cur.execute("UPDATE core.suppliers SET payment_terms_days = payment_terms_days + 5 WHERE supplier_id = 1;")
            s_after = cur.execute("SELECT COUNT(*) FROM core.supplier_history WHERE supplier_id = 1;").fetchone()[0]
            assert s_after == s_before + 1

            cur.execute("ROLLBACK TO SAVEPOINT sp_scd;")
