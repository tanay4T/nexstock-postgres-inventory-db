# NexStock: Quick-Commerce Inventory Database

A PostgreSQL database engineering project modelled on a quick-commerce "dark store" business (think Zepto, Blinkit or Instamart). It covers design, normalization, advanced SQL, performance tuning, concurrency, ETL, security, analytics and recovery on a dataset of about **1 million stock movements**.

> **Status:** In progress. See the [progress tracker](#progress) below. This is a simplified learning model of how quick-commerce works, not any company's real system.

## Why this project

Quick-commerce is a good fit for demonstrating SQL depth because it creates real database problems:

| Business reality | SQL skill demonstrated |
| --- | --- |
| Products with expiry dates | Batch tracking, constraints, triggers |
| Many stores, each with its own stock | Row-level security, partitioning |
| Constant stock changes | 1M-row ledger, window functions |
| Many customers ordering the same item | Locking, isolation levels, deadlocks |
| Frequent price changes | SCD Type 2 history |
| Nested categories | Recursive CTEs |
| Daily sales reporting | Star schema, materialized views |

## Tech stack

PostgreSQL 16 | pgAdmin | Docker Compose | Python (Faker, psycopg) | pgTAP | GitHub Actions

## Quick start

```bash
git clone https://github.com/tanay4T/nexstock-postgres-inventory-db.git
cd nexstock-postgres-inventory-db
docker compose up -d
```

Then open pgAdmin at `http://localhost:5050` and register a server:

| Field | Value |
| --- | --- |
| Host | `db` |
| Port | `5432` |
| User | `nexstock` |
| Password | `nexstock_dev` |

Planned one-command workflow (added as the project progresses):

```bash
make build   # create schemas, tables, functions, triggers, views
make seed    # generate and load ~1M rows
make test    # run pgTAP tests
make bench   # run benchmark queries
```

## Repository structure

```text
nexstock-postgres-inventory-db/
├── docker-compose.yml
├── Makefile
├── docs/                   # requirements, ERDs, data dictionary, ADRs, benchmark report
├── sql/
│   ├── 01_schema/          # tables, partitions
│   ├── 02_constraints/
│   ├── 03_functions/
│   ├── 04_triggers/
│   ├── 05_views/
│   ├── 06_security/        # roles, grants, row-level security
│   ├── 07_analytics/       # star schema
│   ├── queries/            # query library by topic
│   └── tests/              # pgTAP tests
├── python/                 # data generator, ETL runner
├── data/                   # raw messy CSV files
└── .github/workflows/      # CI
```

## Database overview

**Schemas:** `core` (operational data), `staging` (ETL landing area), `audit` (change history), `analytics` (star schema).

| Group | Tables |
| --- | --- |
| Catalogue | `categories`, `brands`, `products`, `product_prices`, `product_bundles` |
| Supply | `suppliers`, `supplier_products`, `purchase_orders`, `purchase_order_items`, `grns`, `grn_items` |
| Locations | `warehouses`, `stock_levels` |
| Inventory | `batches`, `stock_movements`, `stock_transfers`, `stock_transfer_items`, `wastage_records`, `reorder_alerts` |
| Sales | `customers`, `addresses`, `orders`, `order_items`, `payments`, `returns`, `return_items` |
| Operations | `employees`, `delivery_riders` |
| System | `audit_log`, `change_log`, `order_failures`, `etl_run_log`, `rejected_rows` |

## Target & verified data volume (`v0.2`)

| Table | Target | Loaded (`v0.2`) |
| --- | --- | --- |
| `products` | 3,000 | 3,000 |
| `warehouses` | 1 central + 20 dark stores | 21 (1 + 20) |
| `customers` | 50,000 | 50,000 |
| `orders` | 150,000 | 150,000 |
| `order_items` | ~450,000 | 441,629 |
| **`stock_movements`** | **~1,000,000** (partitioned by month) | **1,000,000** |
| `purchase_orders` & `purchase_order_items` | ~20,000 | 13,716 (1,716 + 12,000) |

## Phase 3 highlights (`v0.2`)

- **Materialized view speedup:** Monthly revenue rollup drops from **460.67 ms** (base `orders` + `order_items` hash join & disk sort) to **4.27 ms** on `analytics.mv_daily_sales` (**~108x faster**). See [docs/benchmarks.md](docs/benchmarks.md).
- **Hybrid product search (`core.search_products`):** Combines weighted `tsvector` + `websearch_to_tsquery` (`'amul milk'`, `'dairy -salted'`) with `pg_trgm` fuzzy matching (`'amull mik'`).
- **Automated workflows:** `create_purchase_order` → `receive_goods` (5% tolerance check) → `place_order` / `try_place_order` (atomic FEFO + 2-day expiry exclusion) → `process_return`, synchronized via ledger triggers and `audit.change_log`.

## Key business rules

- Stock is tracked per warehouse, per product and per batch.
- Stock can never go negative.
- Every stock change creates a `stock_movements` row; quantities are never edited silently.
- Sales follow FEFO (First-Expired-First-Out).
- Selling price can never exceed MRP, and price history is preserved.
- Purchase orders and customer orders follow strict state transitions.
- A store manager can only see their own store's data.

Full list: [docs/01_requirements.md](docs/01_requirements.md)

## Features

- [x] Normalized design (UNF to BCNF) with documented decisions
- [x] Partitioned 1M-row transaction table with proven partition pruning
- [x] 75+ documented queries (joins, CTEs, recursive CTEs, window functions, ROLLUP/CUBE)
- [x] Views, materialized views, functions, procedures, triggers
- [x] ACID transactions and concurrency demos (isolation levels, locks, deadlock)
- [x] Index strategy with before/after `EXPLAIN ANALYZE` benchmarks
- [x] Idempotent ETL with rejects table and run log
- [x] SCD Type 2 price and supplier history
- [x] RBAC and row-level security
- [x] Star schema and OLAP queries
- [x] Backup, restore and point-in-time recovery runbook
- [ ] pgTAP test suite running in CI

## Progress

| Phase | Days | Status |
| --- | --- | --- |
| 1. Design | 1–3 | Done |
| 2. Build | 4–8 | Done (`v0.1` — 1M rows, queries 1–40) |
| 3. Advanced SQL | 9–15 | Done (`v0.2` — automation, E2E workflow, queries 41–75) |
| 4. Performance and concurrency | 16–20 | Done (`v0.3` — benchmarks, concurrency, `pgbench`) |
| 5. Data engineering and security | 21–26 | Done (`v0.4` — ETL, DQ, SCD2, RBAC/RLS, star schema, PITR) |
| 6. Testing and finalization | 27–30 | Not started |

## Business questions answered

The query library is organised around 20 business questions, for example:

- Which products are below reorder level in each store?
- Which batches expire in the next 7 days?
- What are the top 10 products by revenue per store per month?
- Which suppliers deliver late, and by how many days?
- What was a product's price on a given past date?

## Documentation

- [Requirements and business rules](docs/01_requirements.md)
- [ER diagrams (conceptual and logical)](docs/02_erd.md)
- [Normalization walkthrough (UNF to BCNF + 4NF/5NF)](docs/03_normalization.md)
- [Physical design & Data Dictionary v1](docs/04_data_dictionary.md)
- [Auto-generated Data Dictionary](docs/data_dictionary.md)
- [Architecture Decision Records (ADRs)](docs/05_adrs.md)
- [DML, DCL, Joins & Subqueries (Q01–Q25)](sql/queries/01_dml_dcl_joins.sql)
- [Aggregations, Filtering & OLAP (Q26–Q40)](sql/queries/02_aggregation_olap.sql)
- [CTEs, Recursive CTEs & BOM (Q41–Q48)](sql/queries/03_ctes_recursive_bom.sql)
- [Window Functions & ABC Pareto (Q49–Q60)](sql/queries/04_window_functions.sql)
- [Advanced Business & Executive Queries (Q61–Q75)](sql/queries/05_advanced_business_queries.sql)
- [Benchmark report (Phase 3 MV & search)](docs/benchmarks.md)
- [Phase 4 Index Strategy](docs/index_strategy.md)
- [Phase 4 Optimization & Pruning Log](docs/optimization_log.md)
- [Phase 4 Master Benchmark & Concurrency Report](docs/benchmark_report.md)
- [SCD Type 2 & Data Quality Queries (Q76–Q80)](sql/queries/06_scd2_dq_queries.sql)
- [OLAP Star Schema Queries (Q81–Q92)](sql/queries/07_olap_star_queries.sql)
- [Security & Access Control Model](docs/security_model.md)
- [Privilege Matrix & RLS Policies](docs/privilege_matrix.md)
- [Backup, Restore & PITR Recovery Runbook](docs/runbooks/recovery_runbook.md)

### `pgbench` Throughput & Latency (`v0.3`)

![pgbench TPS and Latency Chart](docs/bench/pgbench_tps_latency.png)

### Phase 5 Evidence (`v0.4`)

- **Idempotent ETL (`python/etl.py`):** Loads `data/raw/products_dirty.csv` (`290` rows → `100` valid loaded, `190` rejected matching the manifest oracle); rerun with `--force` produces `inserted=0, updated=0, unchanged=100`, and 3 edited names yield `updated=3, unchanged=97`.
- **Data Quality (`audit.v_dq_score`):** 15 rules across 6 dimensions scoring **`100.00%`** across all 9 monitored `core` tables (dropping to `99.97%` on `core.customers` when 20 bad rows are injected in rollback test).
- **RBAC & RLS:** 4 group roles (`nx_admin`, `nx_analyst`, `nx_warehouse_clerk`, `nx_readonly`), 10 RLS policies (`1.15 ms` vs `1.03 ms` superuser on 1M-row ledger), and `analytics.v_customers_masked` PII masking.
- **Star Schema (`analytics`):** `fact_sales` (`441,410` delivered rows) reconciles to the exact rupee (`91,139,246.02 INR`) with OLTP and accelerates monthly L1-category/store aggregation from **`662.19 ms`** (OLTP) to **`93.22 ms`** (star) and **`0.20 ms`** (star MV).

```mermaid
erDiagram
    dim_date ||--o{ fact_sales : date_key
    dim_product ||--o{ fact_sales : product_key
    dim_warehouse ||--o{ fact_sales : warehouse_key
    dim_customer ||--o{ fact_sales : customer_key
    dim_warehouse ||--o{ fact_inventory_snapshot : warehouse_key
    dim_product ||--o{ fact_inventory_snapshot : product_key
    dim_date ||--o{ fact_inventory_snapshot : date_key
    dim_supplier ||--o{ fact_purchase_order_line : supplier_key
    dim_warehouse ||--o{ fact_purchase_order_line : warehouse_key
    dim_product ||--o{ fact_purchase_order_line : product_key
```

| Recovery Metric | Measured (`v0.4`) |
| --- | --- |
| Logical dump (`pg_dump -Fc`) | `4.95 s` (`37 MB`) |
| Logical restore (`pg_restore -j 4`) | `2.91 s` (100% row-count match) |
| Physical base backup (`pg_basebackup`) | `1.47 s` (`556 MB`, `pg_verifybackup` OK) |
| **PITR RTO** (start → promoted & writable) | **`3.87 s`** |
| **PITR RPO** (`archive_timeout = 60`) | **`<= 60 s`** |

## Lessons learned

To be completed at the end of the project.

## Author

**Tanay Sawant** | [LinkedIn](<your-linkedin-url>) | [GitHub](https://github.com/tanay4T)

## License

MIT
