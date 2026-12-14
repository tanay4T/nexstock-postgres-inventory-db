# Day 18: Query Rewrites, Planner Statistics, MVCC Bloat & Partition Pruning Log

All rewrite timings are medians of 5 runs after 1 warm-up (`EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)`).

---

## 1. Query Rewrite Entries

### R1: `NOT IN` vs `NOT EXISTS` (`sql/perf/rewrites/r1*.sql`)
- **Symptom:** Checking dead-stock SKUs across 441,629 order items.
- **Measured:** `r1a_not_in.sql` = **`12.99 ms`** (`56,271` buffers, `Hash Anti Join`) vs `r1b_not_exists.sql` = **`42.66 ms`** (`91,602` buffers, `Merge Anti Join` scanning `idx_order_items_product`).
- **Trade-off / Diagnosis:** Because `order_items.product_id` is `NOT NULL`, PostgreSQL could optimize `NOT IN` into a `Hash Anti Join`. However, on any nullable column `NOT IN` silently returns zero rows if a single `NULL` appears in the subquery; **`NOT EXISTS` remains the safe default** even when the planner picks a merge anti-join.

### R2: Non-Sargable `date_trunc` vs Half-Open Range (`r2*.sql`)
- **Symptom:** Filtering daily store orders via `date_trunc('day', placed_at AT TIME ZONE 'UTC') = DATE '2026-11-15'`.
- **Diagnosis:** Wrapping `placed_at` in `date_trunc` prevents index range lookup on `idx_orders_wh_placed` (scanned 56 blocks across all dates for `warehouse_id = 3`).
- **Change:** `placed_at >= TIMESTAMPTZ '2026-11-15+00' AND placed_at < TIMESTAMPTZ '2026-11-16+00'`.
- **Result:** `0.76 ms` (`56` buffers) → **`0.02 ms`** (`4` buffers) — **`38.0x` speedup**.

### R3: Deep `OFFSET 5000` vs Keyset Pagination (`r3*.sql`)
- **Symptom:** Paging deep into a dark store's historical orders (`OFFSET 5000 LIMIT 20`).
- **Diagnosis:** `OFFSET` forces PostgreSQL to scan and discard 5,000 rows (`1,458` buffers) before returning 20.
- **Change:** Added `idx_orders_wh_placed_id (warehouse_id, placed_at DESC, order_id DESC)` and rewrote to keyset predicate `(placed_at, order_id) < ('2026-05-01+00', 50000) LIMIT 20`.
- **Result:** `0.96 ms` (`1,458` buffers) → **`0.02 ms`** (`9` buffers) — **`48.0x` speedup**, constant O(log N) latency at any page depth.

### R4: Correlated Subquery vs `DISTINCT ON` (`r4*.sql`)
- **Symptom:** Finding the latest-expiring batch per product (`200` products).
- **Diagnosis:** Correlated subquery executed repeated index lookups inside nested loops (`36,834` buffers).
- **Change:** Rewrote using PostgreSQL `DISTINCT ON (p.product_id) ... ORDER BY p.product_id, b.expiry_date DESC, b.batch_id DESC`.
- **Result:** `30.35 ms` (`36,834` buffers) → **`0.93 ms`** (`851` buffers) — **`32.6x` speedup**.

### R5: `SELECT *` vs Covering Columns (`r5*.sql`)
- **Symptom:** Fetching `stock_levels` for `product_id = 42` using `SELECT *`.
- **Diagnosis:** `SELECT *` includes `reserved_quantity` and `updated_at` which are not in `idx_sl_product_cov`, forcing a `Bitmap Heap Scan` back to the table heap (`13` buffers).
- **Change:** Listed only `warehouse_id, quantity`.
- **Result:** `0.02 ms` (`13` buffers, `Bitmap Heap Scan`) → **`0.01 ms`** (`4` buffers, `Index Only Scan`, `Heap Fetches: 0`).

---

## 2. Planner Statistics & Stale Stats Demo

- Added extended dependency statistics `st_prod_cat_brand` on `core.products (category_id, brand_id)` and raised `ALTER TABLE core.order_items ALTER COLUMN product_id SET STATISTICS 1000;` for skewed Zipfian SKUs.
- **Stale stats (`lab.stats_demo`):** Deleting 7,215 rows from `warehouse_id = 2` without `ANALYZE` left the planner expecting thousands of rows (`1.210 ms`); running `ANALYZE lab.stats_demo` updated the estimate to match `489` actual rows (`0.577 ms`).

---

## 3. `pg_stat_statements` Top Offenders (All 75 Queries Run Once)

| Rank | Query Pattern | Calls | Total (`ms`) | Mean (`ms`) | Shared Hits | Rows |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Q39 `CUBE (city, root_category, quarter)` | 1 | `959.99` | `959.99` | `6,288` | 100 |
| 2 | Q44 Recursive `cat_root` revenue rollup | 1 | `679.90` | `679.90` | `6,293` | 10 |
| 3 | Q68 Market-basket self-join on `order_items` | 1 | `624.80` | `624.80` | `9,564` | 25 |
| 4 | Q27 `COUNT(DISTINCT customer_id)` per store | 1 | `621.79` | `621.79` | `5,968` | 20 |
| 5 | Q38 `ROLLUP (root_category, subcategory)` | 1 | `290.32` | `290.32` | `6,287` | 40 |

*Note:* `mean_exec_time` exposes heavy analytical queries (like `CUBE`), whereas `total_exec_time` (= `calls * mean_exec_time`) exposes frequent OLTP queries that dominate aggregate CPU even when each individual call is fast.

---

## 4. MVCC Bloat & Autovacuum Tuning

- **`lab.products_bloat` (3,000 rows, autovacuum disabled):**
  - Baseline size: **`2,048 kB`**
  - After 5 full-table no-op `UPDATE`s: **`10 MB`** (~`5x` table bloat)
  - After `VACUUM (VERBOSE)`: **`10 MB`** (`14,912` dead item identifiers reclaimed internally; OS file size unchanged)
  - After `VACUUM FULL`: **`1,744 kB`** (rewrites table cleanly, but acquires an `ACCESS EXCLUSIVE` lock)
- **Production tuning:** Set `ALTER TABLE core.stock_levels SET (autovacuum_vacuum_scale_factor = 0.02);` so frequent trigger updates trigger autovacuum at 2% dead tuples rather than the 20% default.

---

## 5. Partition Pruning Proof (`core.stock_movements`, `1,000,000` Rows)

| Case | Execution Time | Buffers | Partitions Touched |
| --- | --- | --- | --- |
| **Sargable range** (`moved_at >= '2026-03-01' AND moved_at < '2026-04-01'`) | **`10.505 ms`** | `shared hit=1 read=314` | **1 partition** (`stock_movements_2026_03` only) |
| **Prepared generic plan** (`force_generic_plan`) | **`11.118 ms`** | — | **1 partition** (`Subplans Removed: 12` at run-time) |
| **Anti-pruning** (`date_trunc('month', moved_at AT TIME ZONE 'UTC') = ...`) | **`54.076 ms`** | `shared hit=26 read=3703` | **All 13 partitions** (`5.1x` slower, `11.8x` buffers) |
| **`enable_partition_pruning = off`** | **`42.050 ms`** | `shared hit=1985 read=1806` | **All 13 partitions** |

Default partition check: `SELECT COUNT(*) FROM core.stock_movements_default;` = **`0` rows**.
