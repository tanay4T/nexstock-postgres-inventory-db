#!/usr/bin/env python3
"""
NexStock ETL & Data Quality CLI.

Usage:
  python python/etl.py load products data/raw/products_dirty.csv [--force] [--max-reject-pct 5]
  python python/etl.py dq
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import logging
import os
import sys

from dotenv import load_dotenv
import psycopg
from psycopg import sql

load_dotenv()
DSN = os.getenv("DATABASE_URL", "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock")
log = logging.getLogger("etl")

PIPELINES = {
    "products": {
        "table": ("staging", "products_raw"),
        "columns": ["sku", "name", "brand", "category_path", "mrp", "selling_price", "reorder_level"],
        "procedure": ("staging", "process_products"),
    },
}


def sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load_raw(conn: psycopg.Connection, run_id: int, path: str, name: str, cfg: dict) -> int:
    """COPY CSV into all-TEXT staging table, quarantining ragged rows before staging."""
    cols = cfg["columns"]
    copy_sql = sql.SQL("COPY {} ({}) FROM STDIN").format(
        sql.Identifier(*cfg["table"]),
        sql.SQL(", ").join(sql.Identifier(c) for c in ["run_id", *cols]),
    )
    rows_read = 0
    ragged: list[tuple] = []

    with open(path, newline="", encoding="utf-8-sig") as f, conn.cursor() as cur:
        reader = csv.reader(f)
        header = [h.strip().lower() for h in next(reader)]
        if header != cols:
            raise ValueError(f"Unexpected header {header}, expected {cols}")

        with cur.copy(copy_sql) as cp:
            for row in reader:
                rows_read += 1
                if len(row) != len(cols):
                    ragged.append((run_id, name, reader.line_num, "wrong column count", json.dumps(row)))
                    continue
                cp.write_row((run_id, *row))

        if ragged:
            cur.executemany(
                "INSERT INTO audit.rejected_rows (run_id, source_table, source_row_num, reason, raw_data) "
                "VALUES (%s, %s, %s, %s, %s::jsonb)",
                ragged,
            )

    return rows_read


def run_load(name: str, path: str, force: bool, max_reject_pct: float) -> int:
    cfg = PIPELINES[name]
    file_hash = sha256(path)

    with psycopg.connect(DSN) as conn:
        if not force and conn.execute(
            "SELECT 1 FROM audit.etl_run_log WHERE pipeline = %s AND file_sha256 = %s AND status = 'SUCCESS'",
            (name, file_hash),
        ).fetchone():
            log.info("Same file already loaded (sha256 %s...). Skipping; use --force to rerun.", file_hash[:8])
            return 0

        run_id = conn.execute(
            "INSERT INTO audit.etl_run_log (pipeline, source_file, file_sha256) VALUES (%s, %s, %s) RETURNING run_id",
            (name, path, file_hash),
        ).fetchone()[0]
        conn.commit()  # preserve run_id even if the load fails below

        try:
            rows_read = load_raw(conn, run_id, path, name, cfg)
            conn.execute(
                sql.SQL("CALL {}(%s, %s)").format(sql.Identifier(*cfg["procedure"])),
                (run_id, rows_read),
            )
            conn.commit()
        except Exception as exc:
            conn.rollback()
            conn.execute(
                "UPDATE audit.etl_run_log SET status = 'FAILED', finished_at = now(), "
                "error_message = %s WHERE run_id = %s",
                (str(exc), run_id),
            )
            conn.commit()
            log.exception("run %s failed", run_id)
            return 1

        read, ins, upd, unch, rej = conn.execute(
            "SELECT rows_read, rows_inserted, rows_updated, rows_unchanged, rows_rejected "
            "FROM audit.etl_run_log WHERE run_id = %s",
            (run_id,),
        ).fetchone()

    log.info(
        "run %s OK: read=%s inserted=%s updated=%s unchanged=%s rejected=%s",
        run_id, read, ins, upd, unch, rej,
    )
    if read and (100.0 * rej / read) > max_reject_pct:
        log.warning("reject rate %.1f%% above threshold %.1f%%", 100.0 * rej / read, max_reject_pct)
        return 2
    return 0


def run_dq() -> int:
    with psycopg.connect(DSN) as conn:
        conn.execute("SELECT audit.run_dq_checks()")
        conn.commit()
        for table_name, pct in conn.execute("SELECT table_name, quality_pct FROM audit.v_dq_score ORDER BY 1"):
            log.info("%-25s %s%%", table_name, pct)
        bad = conn.execute(
            "SELECT r.description, l.failing_rows FROM audit.dq_rules r "
            "JOIN audit.v_dq_latest l USING (rule_id) "
            "WHERE r.severity = 'critical' AND l.failing_rows > 0"
        ).fetchall()

    for desc, n in bad:
        log.error("CRITICAL DQ FAILURE: %s (%s rows)", desc, n)
    return 1 if bad else 0


def main() -> None:
    p = argparse.ArgumentParser(prog="etl")
    sub = p.add_subparsers(dest="cmd", required=True)

    load_p = sub.add_parser("load")
    load_p.add_argument("pipeline", choices=PIPELINES)
    load_p.add_argument("file")
    load_p.add_argument("--force", action="store_true")
    load_p.add_argument("--max-reject-pct", type=float, default=5.0)

    sub.add_parser("dq")

    args = p.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")

    if args.cmd == "load":
        sys.exit(run_load(args.pipeline, args.file, args.force, args.max_reject_pct))
    sys.exit(run_dq())


if __name__ == "__main__":
    main()
