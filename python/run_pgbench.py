"""
Day 20: Automated pgbench load-test runner across 6 client counts (1, 4, 8, 16, 32, 64)
comparing Baseline (no secondary indexes) vs Indexed (Day 17/18 indexes),
plus matplotlib TPS & latency chart generation.
"""

from __future__ import annotations

import csv
import pathlib
import re
import subprocess
import matplotlib.pyplot as plt
import psycopg2

ADMIN_DSN = "postgresql://nexstock:nexstock_dev@localhost:5432/postgres"
CLIENTS = [1, 4, 8, 16, 32, 64]
DURATION_SEC = 15


def exec_admin(sql: str) -> None:
    conn = psycopg2.connect(ADMIN_DSN)
    conn.autocommit = True
    try:
        with conn.cursor() as cur:
            cur.execute(sql)
    finally:
        conn.close()


def clone_db(target: str, template: str) -> None:
    exec_admin(
        f"SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
        f"WHERE datname IN ('{target}', '{template}') AND pid <> pg_backend_pid();"
    )
    exec_admin(f"DROP DATABASE IF EXISTS {target};")
    exec_admin(f"CREATE DATABASE {target} TEMPLATE {template};")


def run_one_pgbench(db_name: str, c: int) -> dict:
    cmd = [
        "docker", "compose", "exec", "-T", "db",
        "pgbench", "-U", "nexstock", "-d", db_name,
        "-n", "-c", str(c), "-j", str(min(4, c)), "-T", str(DURATION_SEC),
        "-M", "prepared", "-r",
        "-f", "/sql/bench/read_mix.sql@9",
        "-f", "/sql/bench/place_order.sql@1",
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise RuntimeError(f"pgbench failed ({proc.returncode}):\n{proc.stdout}\n{proc.stderr}")
    out = proc.stdout + "\n" + proc.stderr

    m_tps = re.search(r"tps\s*=\s*([0-9.]+)\s*\(", out)
    m_lat = re.search(r"latency average\s*=\s*([0-9.]+)\s*ms", out)
    m_tx = re.search(r"number of transactions actually processed:\s*(\d+)", out)
    m_err = re.search(r"number of failed transactions:\s*(\d+)", out)

    tps = float(m_tps.group(1)) if m_tps else 0.0
    lat = float(m_lat.group(1)) if m_lat else 0.0
    txs = int(m_tx.group(1)) if m_tx else 0
    errs = int(m_err.group(1)) if m_err else 0
    print(f"  [{db_name}] c={c:2d} -> TPS={tps:8.2f}, avg_lat={lat:6.2f} ms, tx={txs}, errors={errs}")
    return {
        "profile": "baseline" if "baseline" in db_name else "indexed",
        "clients": c,
        "tps": round(tps, 2),
        "avg_latency_ms": round(lat, 2),
        "transactions": txs,
        "failed_transactions": errs,
    }


def make_chart(rows: list[dict], out_path: pathlib.Path) -> None:
    base = [r for r in rows if r["profile"] == "baseline"]
    idx = [r for r in rows if r["profile"] == "indexed"]

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12, 4.8))

    ax1.plot([r["clients"] for r in base], [r["tps"] for r in base], marker="o", label="Baseline (no Day 17 indexes)")
    ax1.plot([r["clients"] for r in idx], [r["tps"] for r in idx], marker="s", label="After Day 17/18 Indexes")
    ax1.set_title("Throughput (TPS) vs Client Count")
    ax1.set_xlabel("Concurrent Clients")
    ax1.set_ylabel("Transactions / sec (TPS)")
    ax1.set_xticks(CLIENTS)
    ax1.grid(True, linestyle="--", alpha=0.5)
    ax1.legend()

    ax2.plot([r["clients"] for r in base], [r["avg_latency_ms"] for r in base], marker="o", label="Baseline (no Day 17 indexes)")
    ax2.plot([r["clients"] for r in idx], [r["avg_latency_ms"] for r in idx], marker="s", label="After Day 17/18 Indexes")
    ax2.set_title("Average Latency vs Client Count")
    ax2.set_xlabel("Concurrent Clients")
    ax2.set_ylabel("Average Latency (ms)")
    ax2.set_xticks(CLIENTS)
    ax2.grid(True, linestyle="--", alpha=0.5)
    ax2.legend()

    fig.suptitle("NexStock pgbench 90% Read / 10% Write Mix (1M-row DB, Docker PostgreSQL 16)", fontsize=12)
    fig.tight_layout()
    fig.savefig(out_path, dpi=150)
    plt.close(fig)
    print(f"Saved chart to {out_path}")


def main() -> None:
    # Remove scratch BRIN tables from main nexstock before cloning indexed benchmark DB
    conn_main = psycopg2.connect("postgresql://nexstock:nexstock_dev@localhost:5432/nexstock")
    conn_main.autocommit = True
    with conn_main.cursor() as cur:
        cur.execute("DROP TABLE IF EXISTS lab.movements_copy, lab.movements_copy_rand;")
    conn_main.close()

    print("Cloning benchmark databases...")
    clone_db("nexstock_bench_baseline", "nexstock_baseline")
    clone_db("nexstock_bench_indexed", "nexstock")

    results: list[dict] = []
    print("\nRunning pgbench on Baseline (no Day 17 indexes)...")
    for c in CLIENTS:
        results.append(run_one_pgbench("nexstock_bench_baseline", c))

    print("\nRunning pgbench on Indexed (Day 17/18 indexes)...")
    for c in CLIENTS:
        results.append(run_one_pgbench("nexstock_bench_indexed", c))

    # Inspect stock_levels dead tuples & autovacuum on indexed bench DB
    c_idx = psycopg2.connect("postgresql://nexstock:nexstock_dev@localhost:5432/nexstock_bench_indexed")
    with c_idx.cursor() as cur:
        cur.execute(
            """
            SELECT relname, n_live_tup, n_dead_tup, last_autovacuum
            FROM pg_stat_user_tables
            WHERE schemaname = 'core' AND relname = 'stock_levels';
            """
        )
        print("\nPost-pgbench stock_levels vacuum stats:", cur.fetchone())
    c_idx.close()

    csv_path = pathlib.Path("docs/bench/pgbench_results.csv")
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(
            f,
            fieldnames=["profile", "clients", "tps", "avg_latency_ms", "transactions", "failed_transactions"],
        )
        w.writeheader()
        w.writerows(results)
    print(f"Saved CSV to {csv_path}")

    make_chart(results, pathlib.Path("docs/bench/pgbench_tps_latency.png"))

    # Cleanup cloned benchmark databases
    exec_admin("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname LIKE 'nexstock_bench_%' AND pid <> pg_backend_pid();")
    exec_admin("DROP DATABASE IF EXISTS nexstock_bench_baseline;")
    exec_admin("DROP DATABASE IF EXISTS nexstock_bench_indexed;")


if __name__ == "__main__":
    main()
