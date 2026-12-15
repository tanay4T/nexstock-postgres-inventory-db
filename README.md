# NexStock: Quick-Commerce Inventory Database (`v1.0`)

[![CI](https://github.com/tanay4T/nexstock-postgres-inventory-db/actions/workflows/ci.yml/badge.svg)](https://github.com/tanay4T/nexstock-postgres-inventory-db/actions/workflows/ci.yml)
![PostgreSQL 16](https://img.shields.io/badge/PostgreSQL-16-336791?logo=postgresql&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)

A production-style PostgreSQL 16 database engineering project modelled on a quick-commerce "dark store" network (1 central hub + 20 dark stores). Covers BCNF schema design, monthly ledger partitioning, 92 documented SQL queries, `EXPLAIN (ANALYZE, BUFFERS)` indexing, MVCC/deadlock/oversell concurrency, idempotent CLI ETL, 15-rule Data Quality, SCD Type 2 history, RBAC + warehouse RLS + PII masking, a 3-fact star schema, WAL PITR recovery, and a 163-test `pgTAP` + `pytest` suite with GitHub Actions CI.

---

## Headline Numbers (Measured)

- **Scale (`SCALE=1.0`, seed time `51.0 s`, full clean-room build + test `104.1 s`):** `1,000,000` `core.stock_movements` (monthly partitions, `0` default-partition spillover), `441,432` `order_items`, `150,000` `orders`, `50,000` `customers`, `57,262` `stock_levels`, `3,000` `products`, `60` documented tables across `4` schemas.
- **Query & Throughput Speedup:** Up to **`908x`** single-query latency reduction (`P08`: `9.08 ms` → `0.01 ms`), **`108x`** materialized-view speedup (`460.67 ms` → `4.27 ms`), **`7.1x`** star-schema rollup (`662.19 ms` → `93.22 ms`, `0.20 ms` MV), and **`5,032 TPS`** peak (`16` clients, **`9.6x`** over baseline) in `pgbench`.
- **Concurrency & Oversell Proof:** `40` concurrent buyers racing for `15` units (`pytest`) → **`15` succeeded, `0` negative balances**; `50` concurrent buyers for `20` units → **`20` succeeded, `30` failed cleanly**; deadlock reproduced (`40P01`) and eliminated via lock ordering.
- **Data Engineering & Security:** Idempotent CLI ETL (`290` messy rows → `100` loaded, `190` reconciled rejects), `15` DQ rules (`100.00%` score), `4` RBAC roles + `10` RLS policies (`1.15 ms` vs `1.03 ms` superuser on `1M` ledger rows).
- **Backup & Recovery:** `pg_dump -Fc` (`4.95 s`, `37 MB`), `pg_restore -j 4` (`2.91 s`, `100%` row-count match), `pg_basebackup` (`1.47 s`, `556 MB`), live WAL PITR **RTO `3.87 s`**, **RPO `<= 60 s`**.
- **Automated Verification:** **`151` `pgTAP` assertions** across 10 files (`5 s` via `pg_prove`) + **`12` `pytest` integration tests** (`16.05 s` on throwaway `TEMPLATE` clones) + **`5/5` mutation checks caught**.

---

## Why This Project

| Business Reality | PostgreSQL Engineering Skill Demonstrated |
| --- | --- |
| Thousands of SKUs with shelf-life expiry | Batch tracking, `CHECK` constraints, FEFO picking, `write_off_expired` `COMMIT` chunking |
| 1 central warehouse + 20 dark stores | Monthly range partitioning + `core.ensure_partitions()`, Row-Level Security (`session_user`) |
| Constant inventory mutations | `1,000,000`-row immutable ledger, trigger-synced `stock_levels`, window functions |
| Concurrent checkouts for hot SKUs | Row-level `FOR UPDATE`, `SKIP LOCKED` picker queue, MVCC isolation demos, deadlock prevention |
| Frequent supplier & MRP price revisions | SCD Type 2 (`core.product_prices` + `core.supplier_history`) with GiST exclusion constraints |
| Arbitrary-depth product categories | Adjacency list + `WITH RECURSIVE` CTEs + BOM explosion with cycle guards |
| Daily executive & category reporting | 3-fact dimensional star schema (`analytics`), `ROLLUP`/`CUBE`/`GROUPING SETS`, materialized views |

---

## Architecture

```mermaid
flowchart LR
  CSV[Dirty CSV files] --> ETL[python/etl.py CLI] --> STG[(staging: all-TEXT + rejects)]
  STG --> CORE[(core: OLTP + partitioned ledger)]
  CORE --> AUD[(audit: change_log, DQ rules, ETL log)]
  CORE --> STAR[(analytics: 5 dims + 3 fact tables)]
  STAR --> RPT[Materialized views & Q01-Q92 library]
  CORE --> WAL[Continuous WAL archive] --> PITR[Point-in-Time Recovery]
  ROLES[RBAC + Warehouse RLS] -.-> CORE
```

Core 8-table OLTP backbone:

```mermaid
erDiagram
    categories ||--o{ products : classifies
    products ||--o{ product_prices : versions
    products ||--o{ batches : lots
    warehouses ||--o{ stock_levels : stores
    batches ||--o{ stock_levels : tracks
    warehouses ||--o{ stock_movements : ledger
    orders ||--|{ order_items : contains
    batches ||--o{ order_items : FEFO_allocates
    purchase_orders ||--o{ grns : receives
```

---

## Quick Start

### Linux / macOS / WSL / CI (`Make`)

```bash
git clone https://github.com/tanay4T/nexstock-postgres-inventory-db.git
cd nexstock-postgres-inventory-db
cp .env.example .env
pip install -r python/requirements.txt

# Build container (Postgres 16 + pgTAP), schema, 1M-row seed (~51s), indexes, star schema & security
make build SCALE=1.0     # ~104s full clean build + test; or SCALE=0.05 (~6.5s seed for fast CI)

# Run 151 pgTAP assertions + 12 pytest integration/concurrency tests
make test
```

### Windows PowerShell

```powershell
Copy-Item .env.example .env
pip install -r python\requirements.txt
.\scripts\run_phase5.ps1 -Clean
```

---

## What's Inside

- [x] Normalized OLTP design (`UNF -> BCNF`) with [ER diagrams](docs/02_erd.md), [normalization notes](docs/03_normalization.md), and [20 ADRs](docs/adr/README.md)
- [x] Monthly `RANGE (moved_at)` partitioned `1M`-row ledger + automated [`core.ensure_partitions()`](sql/01_schema/014_partition_maintenance.sql)
- [x] **92 documented SQL queries** (`Q01`–`Q92`) indexed in [`sql/queries/README.md`](sql/queries/README.md)
- [x] Live views, `WITH CHECK OPTION`, materialized views, hybrid FTS + `pg_trgm` + JSONB [`search_products()`](sql/03_functions/001_catalogue_inventory_fns.sql)
- [x] Triggers, state machines, `SECURITY DEFINER` FEFO checkout, and chunked expiry write-offs
- [x] 12 `EXPLAIN (ANALYZE, BUFFERS)` query speedups, MVCC isolation proof, deadlock fix, and `pgbench` load testing ([Benchmark Report](docs/benchmark_report.md))
- [x] Idempotent CSV ETL CLI (`python/etl.py`), 15-rule DQ framework (`100.00%`), SQL injection demo, and SCD Type 2 history
- [x] RBAC, warehouse RLS, PII masking ([Security Model](docs/security_model.md) & [Privilege Matrix](docs/privilege_matrix.md))
- [x] 3-fact star schema (`fact_sales`, `fact_inventory_snapshot`, `fact_purchase_order_line`)
- [x] Verified `pg_dump`, `pg_basebackup`, and WAL PITR drill ([Recovery Runbook](docs/runbooks/recovery_runbook.md))
- [x] `151` `pgTAP` + `12` `pytest` automated tests, `5/5` mutation checks ([Test Report](docs/test_report.md)), and GitHub Actions CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml))

---

## Evidence

### Performance (`EXPLAIN ANALYZE` & `pgbench`)

![pgbench TPS and Latency Chart](docs/bench/pgbench_tps_latency.png)

| Workload | Before (ms) | After (ms) | Speedup | Technique |
| --- | --- | --- | --- | --- |
| Customer lookup by `lower(email)` (`P08`) | `9.08` | **`0.01`** | `908.0x` | Expression B-tree index |
| Open picker queue `PLACED`/`PACKED` (`P05`) | `8.74` | **`0.01`** | `874.0x` | Partial index (`16 kB`) |
| Order line items (`P04`) | `7.33` | **`0.01`** | `733.0x` | FK index |
| 30d partitioned ledger scan (`P02`) | `4.89` | **`0.01`** | `489.0x` | Composite `(warehouse_id, product_id, moved_at DESC)` |
| Monthly revenue trend (`Q37`) | `460.67` | **`4.27`** | `108.0x` | Materialized view (`mv_daily_sales`) |
| L1 category-store monthly revenue (`analytics`) | `662.19` | **`93.22`** / **`0.20`** | `7.1x` / `3311x` | Star schema `fact_sales` / `mv_star_monthly_cat_sales` |

Full results, buffer counts, trade-offs, and `100x` scale architecture: [docs/benchmark_report.md](docs/benchmark_report.md).

### Test Pyramid & Mutation Testing

| Layer | Runner | Count | Result |
| --- | --- | --- | --- |
| Unit, constraints, triggers, workflows, state machines, RLS, ETL, SCD2, plans | `pg_prove` (`sql/tests/pgtap/*.sql`) | `145` | **PASS** |
| Read-only ledger, partition & star reconciliation | `pg_prove` (`sql/tests/data/10_reconciliation.sql`) | `6` | **PASS** |
| CLI ETL, DQ, injection, `COMMIT` procedures, 40-thread oversell, `SKIP LOCKED` | `pytest` (`python/tests/*.py`) | `12` | **PASS** |
| Mutation suite (`chk_product_prices_le_mrp`, negative trigger, FEFO sort, RLS, `search_path`) | `pg_prove` on `scratch` clones | `5/5` | **CAUGHT** |

See [docs/test_report.md](docs/test_report.md) and [docs/test_traceability.md](docs/test_traceability.md).

### Recovery & Backup (`v0.4` Drill)

| Metric | Measured Result |
| --- | --- |
| Logical backup (`pg_dump -Fc -Z 6`) | `4.95 s` (`37 MB`) |
| Parallel logical restore (`pg_restore -j 4`) | `2.91 s` (`100%` row-count & policy match) |
| Physical base backup (`pg_basebackup` + `pg_verifybackup`) | `1.47 s` (`556 MB`) |
| **PITR RTO** (container start → promoted & writable) | **`3.87 s`** |
| **PITR RPO** (`archive_timeout = 60`) | **`<= 60 s`** |

---

## Documentation Index

- **Design:** [Requirements](docs/01_requirements.md) | [ERDs](docs/02_erd.md) | [Normalization](docs/03_normalization.md) | [ADRs Index](docs/adr/README.md) ([All ADRs](docs/05_adrs.md))
- **Dictionaries & Catalogs:** [Auto-Generated Data Dictionary](docs/data_dictionary.md) | [Query Library Index (Q01–Q92)](sql/queries/README.md)
- **Performance & Quality:** [Benchmark Report](docs/benchmark_report.md) | [Index Strategy](docs/index_strategy.md) | [Optimization Log](docs/optimization_log.md) | [Test & Mutation Report](docs/test_report.md)
- **Security & Operations:** [Security Model](docs/security_model.md) | [Privilege Matrix](docs/privilege_matrix.md) | [Recovery Runbook](docs/runbooks/recovery_runbook.md) | [Problem Log](docs/problem_log.md) | [Lessons Learned](docs/lessons_learned.md)

---

## Limitations

1. **Synthetic dataset:** Generated via seeded NumPy Zipfian/Pareto distributions and Faker (`seed=42`), not real customer traffic.
2. **Single-node Docker VM:** Entire `378 MB` database fits inside `shared_buffers` (`512 MB`) + OS page cache, so warm runs see `shared_hit` rather than cold NVMe I/O.
3. **Simplified quick-commerce model:** Delivery routing, dynamic surge pricing, and payment-gateway webhooks are omitted to keep focus on core inventory and SQL engineering.
4. **Local-only PITR archive:** WAL files archive to a local Docker volume rather than off-host S3/GCS object storage via `pgBackRest`.

## Author

**Tanay Sawant** | [GitHub](https://github.com/tanay4T)

## License

MIT — see [LICENSE](LICENSE).
