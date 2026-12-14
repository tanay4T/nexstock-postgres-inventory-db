"""
Phase 4 Benchmark Runner: 1 warm-up run (discarded) + median of 5 runs with EXPLAIN (ANALYZE, BUFFERS).
Usage: python python/bench.py <label> [--save-plans]
"""

from __future__ import annotations

import csv
import os
import pathlib
import statistics
import sys

try:
    import psycopg

    def connect_db(dsn: str):
        return psycopg.connect(dsn, autocommit=True)
except ImportError:
    import psycopg2  # type: ignore

    def connect_db(dsn: str):
        conn = psycopg2.connect(dsn)
        conn.autocommit = True
        return conn

DSN = os.getenv(
    "NEXSTOCK_DSN",
    "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock",
)
RUNS = 5


def summarize_nodes(plan_node: dict) -> str:
    """Return top node and primary scan/child node summary for readability."""
    top = plan_node["Node Type"]
    sub = plan_node.get("Plans", [])
    if sub:
        return f"{top} -> {sub[0]['Node Type']}"
    return top


def bench(path: pathlib.Path, save_plans: bool, label: str) -> tuple:
    sql = path.read_text(encoding="utf-8").strip().rstrip(";")
    times: list[float] = []
    plan_json = None

    conn = connect_db(DSN)
    try:
        with conn.cursor() as cur:
            for i in range(RUNS + 1):  # run 0 = warm-up, discarded
                cur.execute("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) " + sql)
                plan_json = cur.fetchone()[0][0]
                if i > 0:
                    times.append(plan_json["Execution Time"])

            if save_plans:
                cur.execute("EXPLAIN (ANALYZE, BUFFERS, SETTINGS) " + sql)
                text_lines = [row[0] for row in cur.fetchall()]
                plan_dir = pathlib.Path("docs/bench/plans")
                plan_dir.mkdir(parents=True, exist_ok=True)
                qid = path.stem.split("_")[0]
                (plan_dir / f"{qid}_{label}.txt").write_text(
                    "\n".join(text_lines) + "\n", encoding="utf-8"
                )
    finally:
        conn.close()

    p = plan_json["Plan"]
    return (
        path.stem,
        round(statistics.median(times), 2),
        p.get("Shared Hit Blocks", 0),
        p.get("Shared Read Blocks", 0),
        summarize_nodes(p),
    )


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("Usage: python python/bench.py <label> [--save-plans]")
    label = sys.argv[1]
    save_plans = "--save-plans" in sys.argv[2:]

    files = sorted(pathlib.Path("sql/perf").glob("p*.sql"))
    rows = [bench(f, save_plans, label) for f in files]

    out = pathlib.Path(f"docs/bench/{label}.csv")
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["query", "median_ms", "shared_hit", "shared_read", "top_node"])
        w.writerows(rows)

    for r in rows:
        print(r)


if __name__ == "__main__":
    main()
