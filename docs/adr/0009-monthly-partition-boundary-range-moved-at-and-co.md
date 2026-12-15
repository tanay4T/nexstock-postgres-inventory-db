# ADR-009: Monthly Partition Boundary (`RANGE (moved_at)`) and Composite Primary Key

- **Status:** Accepted
- **Context:** `core.stock_movements` targets ~1M rows/year (~83k rows/month) and feeds time-bounded operational and analytical queries.
- **Decision:** Partition `core.stock_movements` by `RANGE (moved_at)` on calendar-month boundaries (`YYYY-MM-01 00:00:00+00` inclusive to next month exclusive) with 12 monthly partitions (`2026_01`–`2026_12`) plus `stock_movements_default`, and define `PRIMARY KEY (movement_id, moved_at)`.
- **Alternatives Considered:** Weekly partitions (52+ partitions/year adds planner metadata overhead at 1M rows) or yearly partitions (too coarse for pruning).
- **Consequences:**
  - *Pros:* Monthly bounds (~83k rows/partition) give fast partition pruning, clean archival via `DETACH PARTITION`, and predictable B-tree index sizes.
  - *Cons:* PostgreSQL requires the partition key `moved_at` in the primary key; any query omitting `moved_at` scans all partitions.
