# NexStock v1.0 Release Notes

Complete end-to-end PostgreSQL 16 database engineering portfolio project modelled on a quick-commerce dark-store inventory system (~1M ledger rows).

## Headline Metrics (Measured)

- **Scale (`SCALE=1.0`):** `1,000,000` `core.stock_movements` (12+ monthly partitions, `0` default-partition spillover), `441,432` `order_items`, `150,000` `orders`, `50,000` `customers`, `57,262` `stock_levels`, `3,000` `products`, `21` `warehouses` (`1` central + `20` dark stores), `60` documented tables across `core`, `staging`, `audit`, `analytics`.
- **Query & Load Performance:** Up to `908x` query latency reduction (`EXPLAIN (ANALYZE, BUFFERS)`), `108x` materialized-view aggregation speedup (`460.67 ms` → `4.27 ms`), `7.1x` star-schema speedup on category/store rollups (`662.19 ms` → `93.22 ms`, `0.20 ms` MV), and `5,032 TPS` peak (`16` clients, `9.6x` over baseline) in `pgbench`.
- **Data Engineering & Security:** Idempotent CLI ETL (`290` dirty CSV rows → `100` loaded, `190` reconciled rejects), `15`-rule DQ framework (`100.00%` score), GiST-guarded SCD Type 2 prices & suppliers, RBAC (`4` group roles) + warehouse RLS (`10` policies) + PII masking.
- **Recovery & Testing:** Verified `pg_dump` (`4.95 s`), `pg_restore` (`2.91 s`, 100% row match), `pg_basebackup` (`1.47 s`), live WAL PITR (`3.87 s` RTO, `<= 60 s` RPO), **`151` `pgTAP` assertions across 10 files**, **`12` `pytest` integration/concurrency/oversell tests**, **5/5 mutation checks caught**, and **92 indexed SQL queries** (`Q01`–`Q92`).

## Quick Start

```bash
git clone https://github.com/tanay4T/nexstock-postgres-inventory-db.git
cd nexstock-postgres-inventory-db
cp .env.example .env
make build SCALE=1.0 && make test
```
*(Use `SCALE=0.05` for fast ~6.5s CI-scale seeding.)*
