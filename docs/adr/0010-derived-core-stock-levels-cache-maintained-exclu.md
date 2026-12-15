# ADR-010: Derived `core.stock_levels` Cache Maintained Exclusively via Ledger Trigger

- **Status:** Accepted (Phase 3)
- **Context:** Keeping `core.stock_levels` synchronized manually in every routine (`place_order`, `receive_goods`, `process_return`, `write_off_expired`) creates two sources of truth that inevitably drift.
- **Decision:** Only `core.apply_stock_movement()` (`AFTER INSERT ON core.stock_movements`) writes to `core.stock_levels`, paired with `core.block_negative_stock()` (`BEFORE INSERT`). Negative deltas (`quantity < 0`) execute a targeted `UPDATE` rather than `INSERT ... ON CONFLICT DO UPDATE` because PostgreSQL validates `CHECK (quantity >= 0)` on proposed `VALUES` tuples prior to conflict detection.
- **Consequences:**
  - *Pros:* Single source of truth (`stock_movements`), guaranteed ledger reconciliation, and clean transaction-safe negative stock errors (`SQLSTATE 23514`).
  - *Cons:* Bulk loaders must disable or install triggers after initial `COPY` (see ADR-012).
