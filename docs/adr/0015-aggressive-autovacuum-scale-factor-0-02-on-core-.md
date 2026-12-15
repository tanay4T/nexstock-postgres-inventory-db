# ADR-015: Aggressive Autovacuum Scale Factor (`0.02`) on `core.stock_levels`

- **Status:** Accepted (Phase 4)
- **Context:** Every `SALE`, `PURCHASE_RECEIPT`, and `RETURN` updates `core.stock_levels` (`57,163` rows) via `apply_stock_movement()`. Under PostgreSQL's default `autovacuum_vacuum_scale_factor = 0.20`, ~11,400 dead tuples accumulate before vacuum runs, degrading `Index Only Scan` visibility maps (`Heap Fetches > 0`).
- **Decision:** Configure `ALTER TABLE core.stock_levels SET (autovacuum_vacuum_scale_factor = 0.02);` (included in `sql/08_indexes/008_keyset_pagination.sql` / maintenance tuning).
- **Consequences:**
  - *Pros:* Keeps dead tuples low (`772` dead tuples after full `pgbench` load) and preserves `Heap Fetches: 0` on `idx_sl_product_cov`.
  - *Cons:* Slightly higher background autovacuum CPU/I/O on `stock_levels`, negligible at ~57k rows.
