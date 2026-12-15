# ADR-001: Immutable `stock_movements` Ledger + Synchronized `stock_levels` Projection

- **Status:** Accepted
- **Context:** Business rule #6 requires every stock change to create a `stock_movements` row, while checkout and dark-store picklists need sub-millisecond reads of current available quantity (`qty_on_hand - qty_reserved`) per `(warehouse_id, product_id, batch_id)` under high concurrency.
- **Decision:** Keep `core.stock_movements` (~1M rows) as the append-only source of truth, and maintain `core.stock_levels` as a **deliberately denormalized summary table** updated atomically inside the same transaction via trigger/stored procedure.
- **Alternatives Considered:** Computing `SUM(qty_delta)` over `stock_movements` on every order check (too slow at 1M+ rows and provides no fine-grained row lock target for concurrent checkouts).
- **Consequences:**
  - *Pros:* O(1) point lookups and row-level `FOR UPDATE` locking on `stock_levels` during FEFO allocation.
  - *Cons:* Direct `UPDATE`/`DELETE` on `stock_levels` must be blocked from normal roles; reconciliation tests in `pgTAP` must verify `stock_levels.qty_on_hand == SUM(stock_movements.qty_delta)`.
