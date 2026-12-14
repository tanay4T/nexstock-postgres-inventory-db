# Day 3: Architecture Decision Records (ADRs)

Short records capturing deliberate physical design and denormalization choices for NexStock.

---

## ADR-001: Immutable `stock_movements` Ledger + Synchronized `stock_levels` Projection

- **Status:** Accepted
- **Context:** Business rule #6 requires every stock change to create a `stock_movements` row, while checkout and dark-store picklists need sub-millisecond reads of current available quantity (`qty_on_hand - qty_reserved`) per `(warehouse_id, product_id, batch_id)` under high concurrency.
- **Decision:** Keep `core.stock_movements` (~1M rows) as the append-only source of truth, and maintain `core.stock_levels` as a **deliberately denormalized summary table** updated atomically inside the same transaction via trigger/stored procedure.
- **Alternatives Considered:** Computing `SUM(qty_delta)` over `stock_movements` on every order check (too slow at 1M+ rows and provides no fine-grained row lock target for concurrent checkouts).
- **Consequences:**
  - *Pros:* O(1) point lookups and row-level `FOR UPDATE` locking on `stock_levels` during FEFO allocation.
  - *Cons:* Direct `UPDATE`/`DELETE` on `stock_levels` must be blocked from normal roles; reconciliation tests in `pgTAP` must verify `stock_levels.qty_on_hand == SUM(stock_movements.qty_delta)`.

---

## ADR-002: Monthly `RANGE` Partitioning on `core.stock_movements`

- **Status:** Accepted
- **Context:** `stock_movements` is the largest operational table (~1M rows/year, growing continuously), and most operational queries target recent days or a specific month.
- **Decision:** Partition `core.stock_movements` by `RANGE (created_at)` using monthly partitions, with composite primary key `(movement_id, created_at)`.
- **Alternatives Considered:** Hash partitioning on `warehouse_id` (helps single-store isolation, but makes archiving historical months expensive) or unpartitioned table (slower vacuum/index bloat at scale).
- **Consequences:**
  - *Pros:* Enables partition pruning on date-bounded queries and instant `DETACH PARTITION` archival.
  - *Cons:* Foreign keys referencing `stock_movements` are unnecessary (nothing points *to* the ledger), and queries omitting `created_at` scan all partitions.

---

## ADR-003: SCD Type 2 History for Prices & Supplier Costs + Order-Line Snapshots

- **Status:** Accepted
- **Context:** Prices and supplier contract costs change frequently, and historical sales/margin analytics (including Q18: *"What was the price on a given past date?"*) must stay accurate without retroactive recalculation.
- **Decision:** Model `core.product_prices` and `core.supplier_products` as SCD Type 2 tables (`valid_from`, `valid_to`, `is_current`), guarded by a PostgreSQL `EXCLUDE USING gist` constraint on overlapping time ranges. Additionally, **denormalize `unit_price` and `unit_mrp` onto `core.order_items`** at order placement time.
- **Alternatives Considered:** Joining `order_items` to `product_prices` using `orders.placed_at BETWEEN valid_from AND valid_to` for every sales query.
- **Consequences:**
  - *Pros:* Instant order-total and revenue aggregation without range joins, and immunity to late price backfills or discounts.
  - *Cons:* Slight storage overhead (two `NUMERIC(12,2)` columns per order item).

---

## ADR-004: Adjacency List + Recursive CTEs for `core.categories`

- **Status:** Accepted
- **Context:** Business rule #1 requires nested categories of arbitrary depth (`Food -> Dairy -> Milk`), with products attached only to leaf categories.
- **Decision:** Use a simple self-referencing adjacency list (`parent_category_id REFERENCES core.categories(category_id)`) queried via PostgreSQL `WITH RECURSIVE` CTEs, plus an `is_leaf` flag enforced by trigger.
- **Alternatives Considered:** Nested Set (`lft`/`rgt` — expensive subtree inserts/moves) or PostgreSQL `ltree` extension (fast path queries, but non-standard SQL and hides recursive CTE practice).
- **Consequences:**
  - *Pros:* Standard SQL, effortless reparenting, and directly showcases recursive CTE skills.
  - *Cons:* Deep subtree aggregations scan via recursion; mitigated by a small category table (~100–300 rows) and an optional materialized view in Phase 5.

---

## ADR-005: `BIGINT` Identity Primary Keys & `NUMERIC(12,2)` for Currency

- **Status:** Accepted
- **Context:** High-insert tables (`stock_movements`, `order_items`, `orders`) require compact indexes and deterministic ordering.
- **Decision:** Use `BIGINT GENERATED ALWAYS AS IDENTITY` for surrogate keys and `NUMERIC(12,2)` for all monetary values (`mrp`, `selling_price`, `unit_cost`, `total_amount`).
- **Alternatives Considered:** `UUID` v4 primary keys (random distribution causes B-tree page splits and 2x index size) and `INTEGER` (risks 2.1B overflow on high-volume ledger tables).
- **Consequences:**
  - *Pros:* Sequential B-tree inserts, smaller foreign keys, exact decimal math.
  - *Cons:* Internal IDs are predictable; external APIs should expose business keys (`order_number`, `sku`, `po_number`) rather than raw surrogate IDs.

---

## ADR-006: `ENUM` (`core.movement_type`) vs `VARCHAR` + `CHECK` vs Lookup Tables

- **Status:** Accepted (Updated in Phase 2)
- **Context:** Categorical domains differ in how often they change: ledger accounting movement types (`PURCHASE_RECEIPT`, `SALE`, `RETURN`, `TRANSFER_IN`, `TRANSFER_OUT`, `WASTAGE`, `ADJUSTMENT`) are fixed by double-entry/inventory rules, whereas order/PO workflows or payment instruments may evolve.
- **Decision:** Use a native PostgreSQL `ENUM` (`core.movement_type`) for the 7 fixed ledger movement types (4-byte storage on 1M+ rows), and `VARCHAR(N)` + `CHECK` constraints for workflow statuses (`orders.status`, `purchase_orders.status`, `payment_method`), reserving lookup tables for user-editable entities with metadata (`categories`, `brands`).
- **Alternatives Considered:** Lookup tables with foreign keys everywhere (adds unnecessary join overhead on 1M-row ledger scans) or `ENUM` everywhere (harder to retire values via `ALTER TYPE`).
- **Consequences:**
  - *Pros:* Compact 4-byte `movement_type` on 1M+ rows, type-safe SQL, and flexible `CHECK` evolution for order/PO statuses.
  - *Cons:* Removing or renaming an `ENUM` value requires creating a replacement type; acceptable because accounting movement types are fixed.

---

## ADR-007: Database-Enforced State Machines, FEFO Locking & RLS

- **Status:** Accepted
- **Context:** Multiple concurrent checkouts, pickers, and store managers interact with the same inventory. Application code alone cannot guarantee zero negative stock or tenant isolation across ad-hoc SQL/BI tools.
- **Decision:** Enforce PO/Order state transitions, MRP ceiling, 2-day expiry block, and FEFO allocation (`FOR UPDATE SKIP LOCKED`) inside PostgreSQL triggers/procedures, and enforce dark-store isolation (`warehouse_id`) via **Row-Level Security (RLS)** mapped to `core.employees.db_username`.
- **Consequences:**
  - *Pros:* Data invariants hold regardless of which client, ETL job, or SQL console connects.
  - *Cons:* Higher complexity in SQL functions/triggers, requiring disciplined `pgTAP` unit tests for every rule.

---

## ADR-008: Signed Quantities in `core.stock_movements`

- **Status:** Accepted
- **Context:** Inventory movements represent both inflows (`PURCHASE_RECEIPT`, `RETURN`, `TRANSFER_IN`) and outflows (`SALE`, `TRANSFER_OUT`, `WASTAGE`), plus corrections (`ADJUSTMENT`). Storing unsigned quantities forces every balance query to inspect `movement_type` with a `CASE` expression.
- **Decision:** Store `quantity` as a signed `INT` (positive = inbound, negative = outbound) guarded by a table-level `CHECK` constraint pairing each `core.movement_type` with its allowed sign (`> 0`, `< 0`, or `<> 0` for `ADJUSTMENT`).
- **Alternatives Considered:** Unsigned `quantity > 0` relying on `CASE WHEN movement_type IN (...) THEN quantity ELSE -quantity END`.
- **Consequences:**
  - *Pros:* Current stock balance and running totals reduce to a single `SUM(quantity)` across 1M+ rows; impossible to accidentally record a positive `SALE` or negative `PURCHASE_RECEIPT`.
  - *Cons:* Reporting gross outflow volumes requires `ABS(SUM(quantity))` when displaying positive unit counts.

---

## ADR-009: Monthly Partition Boundary (`RANGE (moved_at)`) and Composite Primary Key

- **Status:** Accepted
- **Context:** `core.stock_movements` targets ~1M rows/year (~83k rows/month) and feeds time-bounded operational and analytical queries.
- **Decision:** Partition `core.stock_movements` by `RANGE (moved_at)` on calendar-month boundaries (`YYYY-MM-01 00:00:00+00` inclusive to next month exclusive) with 12 monthly partitions (`2026_01`–`2026_12`) plus `stock_movements_default`, and define `PRIMARY KEY (movement_id, moved_at)`.
- **Alternatives Considered:** Weekly partitions (52+ partitions/year adds planner metadata overhead at 1M rows) or yearly partitions (too coarse for pruning).
- **Consequences:**
  - *Pros:* Monthly bounds (~83k rows/partition) give fast partition pruning, clean archival via `DETACH PARTITION`, and predictable B-tree index sizes.
  - *Cons:* PostgreSQL requires the partition key `moved_at` in the primary key; any query omitting `moved_at` scans all partitions.

---

## ADR-010: Derived `core.stock_levels` Cache Maintained Exclusively via Ledger Trigger

- **Status:** Accepted (Phase 3)
- **Context:** Keeping `core.stock_levels` synchronized manually in every routine (`place_order`, `receive_goods`, `process_return`, `write_off_expired`) creates two sources of truth that inevitably drift.
- **Decision:** Only `core.apply_stock_movement()` (`AFTER INSERT ON core.stock_movements`) writes to `core.stock_levels`, paired with `core.block_negative_stock()` (`BEFORE INSERT`). Negative deltas (`quantity < 0`) execute a targeted `UPDATE` rather than `INSERT ... ON CONFLICT DO UPDATE` because PostgreSQL validates `CHECK (quantity >= 0)` on proposed `VALUES` tuples prior to conflict detection.
- **Consequences:**
  - *Pros:* Single source of truth (`stock_movements`), guaranteed ledger reconciliation, and clean transaction-safe negative stock errors (`SQLSTATE 23514`).
  - *Cons:* Bulk loaders must disable or install triggers after initial `COPY` (see ADR-012).

---

## ADR-011: FEFO Batch Allocation in the Function Layer (`core.place_order`)

- **Status:** Accepted (Phase 3)
- **Context:** Business rules #8 and #9 require selling the earliest-expiring eligible batch (`expiry_date > CURRENT_DATE + 2`) and locking rows deterministically under concurrency.
- **Decision:** Implement FEFO splitting and deterministic `ORDER BY product_id` row locking (`FOR UPDATE OF sl`) inside `core.place_order(...)` rather than inside an `order_items` trigger.
- **Alternatives Considered:** Trigger on `order_items` to allocate batches automatically.
- **Consequences:**
  - *Pros:* One order line requesting 10 units can cleanly split across two batches (`4 + 6`) as two `order_items` + two `stock_movements` rows inside a single atomic transaction, with zero hidden trigger recursion.
  - *Cons:* Callers must place orders through `core.place_order` / `core.try_place_order` rather than raw `INSERT INTO core.orders`.

---

## ADR-012: Trigger Build Order After Bulk Seed (`make build` -> `make seed` -> `make triggers`)

- **Status:** Accepted (Phase 3)
- **Context:** Phase 2's `seed_data.py` loads 1,000,000 `stock_movements` via `COPY` and computes `core.stock_levels` directly via `GROUP BY`. If `trg_stock_movements_sync_levels` is active during bulk loading, every row fires an extra row-level trigger and double-counts `stock_levels` (or blocks on `FOR UPDATE`).
- **Decision:** Keep DDL (`sql/01_schema/`), post-load indexes (`sql/02_constraints/`), views (`sql/05_views/`), functions (`sql/03_functions/`), and triggers (`sql/04_triggers/`) in separate ordered phases so `seed_data.py` runs *before* secondary indexes and triggers are attached.
- **Consequences:**
  - *Pros:* Bulk seeding 1M rows completes in ~50s, secondary indexes build in a single sequential pass, and `stock_levels` reconciles 100% with the ledger on fresh-clone builds.
  - *Cons:* Build scripts (`Makefile`, `scripts/run_phase3.ps1`) must strictly preserve this step ordering.

---

## ADR-013: Targeted Secondary Index Set (Partial, Covering, Composite, Expression) Over Blanket Indexing

- **Status:** Accepted (Phase 4)
- **Context:** Adding 4 B-tree indexes to a 100k-row `stock_movements` batch increased insert latency by **5.25x** (`91.7 ms` → `481.4 ms`), while low-selectivity (`movement_type`) and small-table (`purchase_orders`) indexes went unused.
- **Decision:** Deploy only workload-proven indexes in `sql/08_indexes/`: foreign-key indexes (`orders.customer_id`, `order_items.order_id`, `order_items.product_id`), composite `(warehouse_id, product_id, moved_at DESC)` on the partitioned ledger, partial `idx_orders_open` (`16 kB`), covering `idx_sl_product_cov` (`Heap Fetches: 0`), `lower(email)` expression index, `batches(expiry_date)`, and keyset `(warehouse_id, placed_at DESC, order_id DESC)`.
- **Consequences:**
  - *Pros:* `pgbench` throughput improved `9.1x`–`25.1x` (`1,705`–`5,032 TPS`) with minimal storage footprint.
  - *Cons:* Future queries on new columns must justify their write amplification via `EXPLAIN (ANALYZE, BUFFERS)` and `pg_stat_user_indexes`.

---

## ADR-014: `READ COMMITTED` + Explicit `FOR UPDATE` Lock Ordering for `core.place_order`

- **Status:** Accepted (Phase 4)
- **Context:** Choosing an isolation level for `core.place_order` trades off serialization retries against concurrency correctness.
- **Decision:** Keep PostgreSQL's default `READ COMMITTED` combined with deterministic `ORDER BY product_id` + `SELECT ... FOR UPDATE OF sl` FEFO batch locking inside `core.place_order`, rather than running every checkout under `SERIALIZABLE`.
- **Alternatives Considered:** `SERIALIZABLE` with client-side retry loops on every order (causes frequent `40001` aborts on hot Zipfian SKUs, as seen in our 20-thread test requiring 29 retries).
- **Consequences:**
  - *Pros:* Zero `40001` retry storms, zero deadlocks under opposite-order baskets, and verified **0 oversells** across 50 concurrent threads (`20` units → `20` succeeded, `30` failed cleanly).
  - *Cons:* Requires all stock-consuming code paths to go through `place_order` (or respect `product_id` lock ordering) to guarantee deadlock freedom.

---

## ADR-015: Aggressive Autovacuum Scale Factor (`0.02`) on `core.stock_levels`

- **Status:** Accepted (Phase 4)
- **Context:** Every `SALE`, `PURCHASE_RECEIPT`, and `RETURN` updates `core.stock_levels` (`57,163` rows) via `apply_stock_movement()`. Under PostgreSQL's default `autovacuum_vacuum_scale_factor = 0.20`, ~11,400 dead tuples accumulate before vacuum runs, degrading `Index Only Scan` visibility maps (`Heap Fetches > 0`).
- **Decision:** Configure `ALTER TABLE core.stock_levels SET (autovacuum_vacuum_scale_factor = 0.02);` (included in `sql/08_indexes/008_keyset_pagination.sql` / maintenance tuning).
- **Consequences:**
  - *Pros:* Keeps dead tuples low (`772` dead tuples after full `pgbench` load) and preserves `Heap Fetches: 0` on `idx_sl_product_cov`.
  - *Cons:* Slightly higher background autovacuum CPU/I/O on `stock_levels`, negligible at ~57k rows.

---

## ADR-016: Idempotent Staging ETL (`all-TEXT` + SHA-256 + `ON CONFLICT ... IS DISTINCT FROM`)

- **Status:** Accepted (Phase 5)
- **Context:** Raw vendor CSVs contain currency symbols (`₹1,299.00`), mixed case, blank names, ragged columns, and duplicate SKUs. Failing on the first bad row loses reject diagnostics, while unconditional `DO UPDATE` rewrites unchanged rows.
- **Decision:** Land raw rows into `all-TEXT` `staging.products_raw`, quarantine ragged/invalid rows into `audit.rejected_rows`, dedupe within the file (`latest row_num wins`), upsert with `WHERE (...) IS DISTINCT FROM (...)`, track file `file_sha256` in `audit.etl_run_log`, and count inserts vs updates via `RETURNING (xmax = 0)`.
- **Consequences:**
  - *Pros:* Repeated loads insert/update zero rows; every input row is mathematically reconciled (`inserted + updated + unchanged + rejected = rows_read`).
  - *Cons:* `xmax = 0` relies on PostgreSQL MVCC tuple header internals (version-specific assumption, documented and covered by pytest).

---

## ADR-017: Dual SCD Type 2 Pattern (Controlled Function for Prices, Trigger for Suppliers)

- **Status:** Accepted (Phase 5)
- **Context:** Price changes come from ETL/merchandising APIs, whereas supplier master records may be updated by multiple admin paths. `core.product_prices` is now the single source of truth for `mrp` and `selling_price`.
- **Decision:** Enforce prices exclusively via `core.set_product_price(...)` (closing prior row and opening new row inside `FOR UPDATE`), and track supplier changes via `core.track_supplier_history()` trigger using `clock_timestamp()` (avoiding zero-width `tstzrange` if updated twice in one transaction). Guard both with `EXCLUDE USING gist (... tstzrange(valid_from, valid_to) WITH &&)`.
- **Consequences:**
  - *Pros:* Overlapping validity windows are structurally impossible at the DB level; point-in-time pricing (`Q18`/`Q76`) is exact.

---

## ADR-018: Warehouse Row-Level Security with `session_user` & `SECURITY DEFINER` Workflows

- **Status:** Accepted (Phase 5)
- **Context:** Store clerks (`nx_warehouse_clerk`) must only read/mutate their assigned store's inventory and orders, while database triggers need write access to `stock_levels` and `change_log`.
- **Decision:** Enable RLS on `stock_levels`, `stock_movements`, `orders`, `wastage_records`, and `order_items` using `warehouse_id = ANY (core.visible_warehouses())`, where `visible_warehouses()` inspects `session_user` (not `current_user`). Set `security_invoker = true` on operational views, revoke direct table writes from clerks, and mark `place_order`, `receive_goods`, and `process_return` `SECURITY DEFINER SET search_path = core, pg_temp`.
- **Consequences:**
  - *Pros:* RLS filter pushes into partition indexes (`1.15 ms` vs `1.03 ms` superuser on 1M rows), and analysts see customer data only through `analytics.v_customers_masked`.
  - *Cons:* Superusers and table owners bypass RLS by design; materialized views do not support RLS and are withheld from store clerks.

---

## ADR-019: Dimensional Star Schema with Three Fact Grains & Monthly Inventory Snapshots

- **Status:** Accepted (Phase 5)
- **Context:** Normalized OLTP revenue aggregation across recursive categories took `662.19 ms`. Daily batch snapshots across 21 stores × 3,000 SKUs × 365 days (~23M rows) would be oversized for single-node analytics.
- **Decision:** Build three explicit fact grains in `analytics`: `fact_sales` (transaction grain, delivered order lines, trailing 7-day watermark idempotent upsert), `fact_inventory_snapshot` (monthly month-end densified balance), and `fact_purchase_order_line` (accumulating snapshot updated across PO milestones), with `-1` Unknown members in every dimension.
- **Consequences:**
  - *Pros:* Star queries drop category-store monthly aggregation from `662.19 ms` to `93.22 ms` (`7.1x`), and `mv_star_monthly_cat_sales` drops it to `0.20 ms`.

---

## ADR-020: Hybrid Backup Strategy (`pg_dump` + `pg_basebackup` + Continuous WAL Archiving)

- **Status:** Accepted (Phase 5)
- **Context:** `pg_dump` enables portable single-table recovery but cannot recover to a point between nightly dumps; `pg_basebackup` + WAL archiving enables PITR.
- **Decision:** Combine daily `pg_dump -Fc` + `pg_dumpall --globals-only` with weekly `pg_basebackup` and `archive_mode = on` (`archive_timeout = 60`). Restores run into an isolated container (`nexstock_pitr`, archiving disabled) verified via `pg_is_in_recovery() = false`.
- **Consequences:**
  - *Pros:* Verified **RPO `<= 60s`** and **RTO `3.87s`** on a 378 MB cluster (`556 MB` base backup, `37 MB` compressed dump).
