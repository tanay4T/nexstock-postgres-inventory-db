# NexStock Phase 4: Performance & Concurrency Benchmark Report

---

## 1. Environment

- **PostgreSQL Version:** `PostgreSQL 16.13 (Debian 16.13-1.pgdg13+1) on x86_64-pc-linux-gnu` (Docker container `postgres:16`)
- **Host / Docker Resources:** Windows 11 host (`24,284 MB` RAM); Docker Desktop Linux VM (`20` vCPUs, `11.54 GiB` RAM)
- **PostgreSQL Settings (`docker-compose.yml`):**
  - `shared_preload_libraries = pg_stat_statements`
  - `shared_buffers = 512MB`
  - `effective_cache_size = 1GB`
  - `work_mem = 32MB`
  - `random_page_cost = 1.1`
  - `track_io_timing = on`
  - `log_lock_waits = on`, `deadlock_timeout = 1s`, `log_min_duration_statement = 500`

---

## 2. Dataset (`v0.3`)

- **Total database size (`nexstock`):** **`378 MB`**
- **Key row counts:** `stock_movements = 1,000,000` (12 monthly partitions + empty default), `order_items = 441,629`, `orders = 150,000`, `customers = 50,000`, `stock_levels = 57,163`, `batches = 26,041`, `purchase_order_items = 12,000`, `purchase_orders = 1,716`, `products = 3,000`, `warehouses = 21`.

---

## 3. Methodology

- Baseline database `nexstock_baseline` was frozen after `VACUUM ANALYZE` with only primary keys, unique constraints, exclusion constraints, and Day 12 GIN search indexes active.
- Every query in `sql/perf/p01..p10` and `sql/perf/rewrites/r1..r5` uses literal predicates and was measured via `python/bench.py` (`1` warm-up run discarded + **median of 5 runs** with `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)`).
- Each Day 17 index migration (`001`–`008`) was applied and re-measured incrementally; full raw CSVs and plans are archived in `docs/bench/` and `docs/bench/plans/`.

---

## 4. Before/After Query Results (12 Measured Comparisons)

| ID | Workload | Before (ms) | After (ms) | Speedup | Buffers Before → After | Change Applied |
| --- | --- | --- | --- | --- | --- | --- |
| **P01** | Product stock across stores (`pid=42`) | `0.36` | **`0.02`** | `18.0x` | `300` → `4` | `idx_sl_product_cov` (`Index Only Scan`, `Heap Fetches: 0`) |
| **P02** | Ledger 30d (`wh=2, pid=42, Nov`) | `4.89` | **`0.01`** | `489.0x` | `1,160` → `3` | `idx_sm_wh_prod_time` |
| **P03** | Customer last 10 orders | `4.54` | **`0.01`** | `454.0x` | `2,202` → `4` | `idx_orders_customer` |
| **P04** | Line items of one order | `7.33` | **`0.01`** | `733.0x` | `3,759` → `4` | `idx_order_items_order` |
| **P05** | Open picker queue (`PLACED`/`PACKED`) | `8.74` | **`0.01`** | `874.0x` | `2,202` → `1` | `idx_orders_open` (partial index, `16 kB`) |
| **P06** | Top 10 SKUs store-month (`wh=3, Nov`) | `22.86` | **`1.90`** | `12.0x` | `6,067` → `3,043` | `idx_order_items_order` + `idx_orders_wh_placed` |
| **P07** | Batches expiring in 7 days | `1.26` | **`0.29`** | `4.3x` | `272` → `598` | `idx_batches_expiry` |
| **P08** | Customer lookup by `lower(email)` | `9.08` | **`0.01`** | `908.0x` | `570` → `4` | `idx_customers_email_lower` |
| **P09** | Dead stock `NOT EXISTS` (30d) | `50.68` | **`30.70`** | `1.7x` | `6,281` → `134,935` | `idx_order_items_product` |
| **R2** | `date_trunc` → sargable range | `0.76` | **`0.02`** | `38.0x` | `56` → `4` | Half-open `[start, end)` predicate |
| **R3** | `OFFSET 5000` → Keyset pagination | `0.96` | **`0.02`** | `48.0x` | `1,458` → `9` | Keyset `(placed_at, order_id) < (...)` + `idx_orders_wh_placed_id` |
| **R4** | Correlated subquery → `DISTINCT ON` | `30.35` | **`0.93`** | `32.6x` | `36,834` → `851` | Single-pass `DISTINCT ON` |

*(Plus Day 11 materialized view comparison in [docs/benchmarks.md](benchmarks.md): `460.67 ms` base tables vs `4.27 ms` `analytics.mv_daily_sales` = `108.0x`.)*

---

## 5. Partition Pruning Side-by-Side (`core.stock_movements`)

**With pruning (`10.505 ms`, `315` buffers, 1 partition):**
```text
Aggregate  (actual time=10.488..10.489 rows=1 loops=1)
  ->  Index Only Scan using stock_movements_2026_03_pkey on stock_movements_2026_03
        Index Cond: (moved_at >= '2026-03-01+00' AND moved_at < '2026-04-01+00')
        Heap Fetches: 0
```

**Defeated by `date_trunc` (`54.076 ms`, `3,729` buffers, all 13 partitions):**
```text
Finalize Aggregate  (actual time=52.283..54.032 rows=1 loops=1)
  ->  Gather  (Workers Planned: 2, Workers Launched: 2)
        ->  Parallel Append
              ->  Parallel Index Only Scan on stock_movements_2026_10 ... (Rows Removed: 92463)
              ->  ... (all 12 monthly partitions + stock_movements_default scanned)
```

---

## 6. Concurrency Verification (`python/concurrency_demos.py`)

### Isolation Levels Observed in PostgreSQL 16

| Level | Dirty Read | Non-Repeatable Read | Phantom Read | Write Skew | Verified Behavior |
| --- | --- | --- | --- | --- | --- |
| `READ UNCOMMITTED` | **No** | Possible | Possible | Possible | Acts identically to `READ COMMITTED`; uncommitted `999` hidden, saw `10` |
| `READ COMMITTED` (default) | **No** | Yes (`10 -> 4`) | Yes (`3 -> 4`) | Possible | Snapshot refreshed per statement |
| `REPEATABLE READ` | **No** | **No** (`10 == 10`) | **No** (`cnt = 3`) | **Possible** (`sum = 0`) | Concurrent update throws `40001`; write skew across two rows still succeeds |
| `SERIALIZABLE` | **No** | **No** | **No** | **No** (`40001`) | SSI detects read-write cycle and aborts one transaction (`40001`); 20-thread retry loop preserved `sum = 1 >= 1` with `29` retries |

### Locking, Deadlocks & Oversell Protection

- **`NOWAIT` & Advisory Locks:** `FOR UPDATE NOWAIT` immediately raises `55P03` (`LockNotAvailable`); `pg_try_advisory_lock(hashtext('reorder_job'))` grants mutual exclusion (`True` / `False`).
- **`FOR UPDATE SKIP LOCKED` Picker Queue:** 3 concurrent threads claiming `PLACED` orders (`LIMIT 5`) returned `[5, 5, 5]` (`15` disjoint `order_id`s, zero overlap, zero waiting).
- **Deadlock Reproduction & Fix:** `lab.stock_demo` (`2->3` vs `3->2`) and `core.place_order_unordered` (`[7,4]` vs `[4,7]`) both triggered `SQLSTATE 40P01: deadlock detected` after `deadlock_timeout = 1s` (captured in Docker logs). Production `core.place_order` sorts items by `product_id` before taking `FOR UPDATE OF sl`, preventing circular lock waits.
- **50-Thread Oversell Test:** Seeded `20` units at store `2`, fired `50` concurrent `core.try_place_order(..., qty=1)` threads behind a `threading.Barrier(50)` → **exactly `20` succeeded**, **`30` failed cleanly**, final `stock_levels = 0`, and `SUM(stock_movements) = 0`.

---

## 7. `pgbench` Load Test (`90%` Read / `10%` `core.try_place_order`)

Ran 15s prepared-mode runs (`-M prepared -n -f /sql/bench/read_mix.sql@9 -f /sql/bench/place_order.sql@1`) on isolated template clones (`nexstock_bench_baseline` vs `nexstock_bench_indexed`).

| Clients | Baseline TPS | Baseline Avg Latency (ms) | Indexed TPS | Indexed Avg Latency (ms) | TPS Speedup | Errors |
| --- | --- | --- | --- | --- | --- | --- |
| `1` | `67.87` | `14.73` | **`1,705.18`** | `0.59` | **`25.1x`** | `0` |
| `4` | `251.63` | `15.90` | **`3,858.12`** | `1.04` | **`15.3x`** | `0` |
| `8` | `395.77` | `20.21` | **`4,591.01`** | `1.74` | **`11.6x`** | `0` |
| `16` | `523.67` | `30.55` | **`5,032.02`** | `3.18` | **`9.6x`** | `0` |
| `32` | `550.86` | `58.09` | **`5,027.15`** | `6.37` | **`9.1x`** | `0` |
| `64` | `547.27` | `116.94` | **`4,956.54`** | `12.91` | **`9.1x`** | `0` |

![pgbench TPS and Latency Chart](bench/pgbench_tps_latency.png)

- **Throughput Knee:** Peak throughput on the indexed database occurs at **`16` clients (`5,032 TPS`, `3.18 ms`)**; beyond `16` clients (`32` and `64`), TPS plateaus/dips (`4,957 TPS`) while latency quadruples (`12.91 ms`) due to CPU scheduling and Zipfian row-lock contention on hot SKUs.
- **Autovacuum Verification:** Immediately after the indexed `pgbench` run, `core.stock_levels` showed `n_live_tup = 57,163`, `n_dead_tup = 772`, and a completed `last_autovacuum` under the tuned `0.02` scale factor.

---

## 8. Trade-offs & 100x Scale Plan

- **Index Write Amplification:** Adding 4 B-tree indexes slowed 100k `stock_movements` inserts from **`91.70 ms` to `481.41 ms` (`5.25x`)**. Therefore, bulk ETL/seeding loads *before* building secondary indexes, and unused indexes (like `idx_po_supplier_expected`) are dropped.
- **Star Schema vs Normalized OLTP Trade-off:** `analytics.fact_sales` accelerated monthly L1-category/store revenue rollup from **`662.19 ms` (OLTP) to `93.22 ms` (`7.1x`)** (`0.20 ms` via `mv_star_monthly_cat_sales`), at the cost of ETL refresh lag (`CALL analytics.load_star()`) and extra storage (`441,410` fact rows); conversely, single-order / customer point lookups (`P03`: `0.01 ms`, `P04`: `0.01 ms`) remain faster directly on indexed OLTP tables.
- **At 100x Scale (~100M `stock_movements`, 2,000 dark stores):**
  - Place a PgBouncer connection pool in front of PostgreSQL capped near the 16–24 connection throughput knee rather than letting 500+ app threads thrash locks.
  - Sub-partition or hash-shard by `warehouse_id` / region, use `BRIN` on time-ordered archive partitions (`24 kB` vs `10 MB`), and stream cold partitions to object storage via `DETACH PARTITION`.
  - Offload heavy `CUBE`/cohort BI scans to a read replica or `analytics` star-schema materialized tables.

---

## 9. Limitations

- Benchmarks ran on a single-machine Docker Desktop VM where disk cache fits the entire `378 MB` dataset in RAM (`shared_hit` dominates over physical disk reads).
- Synthetic Zipfian (`1.2`–`1.3`) distributions model hot-SKU contention realistically, but real flash-sale bursts or multi-region WAN replication latencies are not represented here.
