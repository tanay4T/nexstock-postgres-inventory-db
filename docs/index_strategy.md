# Day 17: Indexing Strategy & Measured Trade-offs

All measurements were collected using `python/bench.py` (1 warm-up run discarded + median of 5 runs, `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)`) after `VACUUM ANALYZE`, applying each index group sequentially.

---

## 1. Incremental Before/After Index Impact

| Query | Baseline (ms) | After Indexes (ms) | Speedup | Primary Index Added | Index Size | Plan Change |
| --- | --- | --- | --- | --- | --- | --- |
| **P01** Stock across stores (`product_id = 42`) | `0.36` (`300` blk) | **`0.02`** (`4` blk) | `18.0x` | `idx_sl_product_cov` (`INCLUDE (warehouse_id, quantity)`) | `1,792 kB` | `Index Scan (stock_levels_pkey)` → `Index Only Scan (Heap Fetches: 0)` |
| **P02** Ledger 30d (`wh=2, prod=42, Nov`) | `4.89` (`1,160` blk) | **`0.01`** (`3` blk) | `489.0x` | `idx_sm_wh_prod_time` (`(warehouse_id, product_id, moved_at DESC)`) | `29 MB` (13 parts) | `Sort -> Seq Scan` → `Incremental Sort -> Index Scan` |
| **P03** Customer last 10 orders | `4.54` (`2,202` blk) | **`0.01`** (`4` blk) | `454.0x` | `idx_orders_customer` (`(customer_id, placed_at DESC)`) | `4,640 kB` | `Limit -> Sort (Seq Scan)` → `Limit -> Index Scan` |
| **P04** Order line items (`order_id = 75000`) | `7.33` (`3,759` blk) | **`0.01`** (`4` blk) | `733.0x` | `idx_order_items_order` (`(order_id)`) | `6,616 kB` | `Gather -> Parallel Seq Scan` → `Index Scan` |
| **P05** Open orders picker queue (`wh=3`) | `8.74` (`2,202` blk) | **`0.01`** (`1` blk) | `874.0x` | `idx_orders_open` (`WHERE status IN ('PLACED','PACKED')`) | **`16 kB`** | `Limit -> Sort (Seq Scan)` → `Limit -> Index Scan` |
| **P06** Top 10 products store-month (`wh=3, Nov`) | `22.86` (`6,067` blk) | **`1.90`** (`3,043` blk) | `12.0x` | `idx_order_items_order` + `idx_orders_wh_placed` | `8,504 kB` | `Seq Scan + Hash Join` → `Index Scan + Nested Loop` |
| **P07** Batches expiring in 7 days | `1.26` (`272` blk) | **`0.29`** (`598` blk) | `4.3x` | `idx_batches_expiry` (`(expiry_date)`) | `208 kB` | `Sort -> Seq Scan` → `Index Scan` |
| **P08** Customer lookup by `lower(email)` | `9.08` (`570` blk) | **`0.01`** (`4` blk) | `908.0x` | `idx_customers_email_lower` (`(lower(email))`) | `2,008 kB` | `Seq Scan` → `Index Scan` |
| **P09** Dead stock `NOT EXISTS` (30d) | `50.68` (`6,281` blk) | **`30.70`** | `1.7x` | `idx_order_items_product` (`(product_id)`) | `3,168 kB` | `Hash Anti Join` → `Merge Anti Join` |
| **P10** Supplier late deliveries | `0.92` (`41` blk) | `0.97` (`41` blk) | `1.0x` | `idx_grns_po_id` (`56 kB`) | `56 kB` | Kept `Hash Join` (`Seq Scan` faster on 41 pages) |

---

## 2. Index Rules Demonstrated

1. **Leftmost Prefix (`idx_sm_wh_prod_time`):**
   - `WHERE warehouse_id = 2 AND product_id = 42 AND moved_at >= '2026-11-01'` uses `idx_sm_wh_prod_time` (`0.027 ms`, `3` buffers).
   - `WHERE moved_at >= '2026-11-15' AND moved_at < '2026-11-16'` **cannot** use `idx_sm_wh_prod_time` (leading columns `warehouse_id, product_id` are absent); planner falls back to `stock_movements_2026_11_pkey` (`2.540 ms`, `354` buffers).
2. **Visibility Map & Index-Only Scans (`VACUUM`):**
   - `idx_sl_product_cov (product_id) INCLUDE (warehouse_id, quantity)` returns all 10 store rows for `product_id = 42` in `0.019 ms` with `Index Only Scan ... Heap Fetches: 0` (`4` shared hits) after `VACUUM core.stock_levels`.
3. **Expression Index Exact Match:**
   - `idx_customers_email_lower ON core.customers (lower(email))` only triggers when the predicate uses `lower(email)` (`0.023 ms`, `4` buffers).
   - Note: `moved_at::date` on `TIMESTAMPTZ` is `STABLE` (depends on session `TimeZone`), so PostgreSQL rejects indexing it directly; use `(moved_at AT TIME ZONE 'Asia/Kolkata')::date` when an immutable daily expression index is required.
4. **Low-Selectivity Column (`movement_type`):**
   - Creating an index on `movement_type` and querying `WHERE movement_type = 'SALE'` (~44% of 1M rows) yielded `23.183 ms` across 13 partitions; on non-covering reads it offers no benefit over sequential scan and was dropped.

---

## 3. BRIN vs B-tree Demo (`1,000,000` Rows)

| Table Layout | `correlation(moved_at)` | Table Size | B-tree Size | BRIN Size | Scan Plan & Execution Time |
| --- | --- | --- | --- | --- | --- |
| `lab.movements_copy` (ordered by `moved_at`) | **`1.0000`** | `99 MB` | `10 MB` | **`24 kB`** (`~426x` smaller) | `Index Only Scan (idx_copy_btree)`: `4.433 ms` (`495` buffers) |
| `lab.movements_copy_rand` (`ORDER BY random()`) | **`0.0062`** | `99 MB` | — | `24 kB` | BRIN ignored → `Parallel Seq Scan`: `40.626 ms` (`12,672` buffers) |

**Takeaway:** BRIN only works when physical row order correlates closely with the indexed column (`correlation` near `±1.0`). When rows are inserted out of order, min/max block-range summaries span the entire table and BRIN becomes useless.

---

## 4. Write Cost, Index Sizes & Unused Index Audit

- **Write amplification (`sql/lab/day17_write_cost.sql`, 100,000 rows inserted into `lab.movements_write_test`):**
  - `0` indexes: **`91.696 ms`**
  - `4` B-tree indexes: **`481.406 ms`** (**`5.25x` slower inserts**)
- **Unused index check (`pg_stat_user_indexes`):**
  - `idx_po_supplier_expected` on `core.purchase_orders (1,716 rows)` recorded `idx_scan = 0` because PostgreSQL prefers a sequential hash join across 41 pages. Removed from active index deployment.
  - `idx_orders_open` (partial index on `PLACED`/`PACKED`) uses only **`16 kB`** while accelerating picker-queue reads by **`874x`**.

---

## 5. Partitioned Index Creation in Production

Running `CREATE INDEX ... ON core.stock_movements (...)` locks and builds child indexes across all partitions sequentially, and `CREATE INDEX CONCURRENTLY` is **not allowed** directly on a partitioned parent. In zero-downtime production deployments:
1. Run `CREATE INDEX idx_sm_wh_prod_time ON ONLY core.stock_movements (...);` (metadata-only invalid parent index).
2. Run `CREATE INDEX CONCURRENTLY ...` on each monthly partition independently.
3. Attach each child index with `ALTER INDEX core.idx_sm_wh_prod_time ATTACH PARTITION ...;`.
