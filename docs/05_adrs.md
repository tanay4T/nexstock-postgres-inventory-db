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
