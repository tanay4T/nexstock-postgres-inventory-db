# ADR-013: Targeted Secondary Index Set (Partial, Covering, Composite, Expression) Over Blanket Indexing

- **Status:** Accepted (Phase 4)
- **Context:** Adding 4 B-tree indexes to a 100k-row `stock_movements` batch increased insert latency by **5.25x** (`91.7 ms` → `481.4 ms`), while low-selectivity (`movement_type`) and small-table (`purchase_orders`) indexes went unused.
- **Decision:** Deploy only workload-proven indexes in `sql/08_indexes/`: foreign-key indexes (`orders.customer_id`, `order_items.order_id`, `order_items.product_id`), composite `(warehouse_id, product_id, moved_at DESC)` on the partitioned ledger, partial `idx_orders_open` (`16 kB`), covering `idx_sl_product_cov` (`Heap Fetches: 0`), `lower(email)` expression index, `batches(expiry_date)`, and keyset `(warehouse_id, placed_at DESC, order_id DESC)`.
- **Consequences:**
  - *Pros:* `pgbench` throughput improved `9.1x`–`25.1x` (`1,705`–`5,032 TPS`) with minimal storage footprint.
  - *Cons:* Future queries on new columns must justify their write amplification via `EXPLAIN (ANALYZE, BUFFERS)` and `pg_stat_user_indexes`.
