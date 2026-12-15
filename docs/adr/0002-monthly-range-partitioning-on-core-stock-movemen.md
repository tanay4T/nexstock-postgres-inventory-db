# ADR-002: Monthly `RANGE` Partitioning on `core.stock_movements`

- **Status:** Accepted
- **Context:** `stock_movements` is the largest operational table (~1M rows/year, growing continuously), and most operational queries target recent days or a specific month.
- **Decision:** Partition `core.stock_movements` by `RANGE (created_at)` using monthly partitions, with composite primary key `(movement_id, created_at)`.
- **Alternatives Considered:** Hash partitioning on `warehouse_id` (helps single-store isolation, but makes archiving historical months expensive) or unpartitioned table (slower vacuum/index bloat at scale).
- **Consequences:**
  - *Pros:* Enables partition pruning on date-bounded queries and instant `DETACH PARTITION` archival.
  - *Cons:* Foreign keys referencing `stock_movements` are unnecessary (nothing points *to* the ledger), and queries omitting `created_at` scan all partitions.
