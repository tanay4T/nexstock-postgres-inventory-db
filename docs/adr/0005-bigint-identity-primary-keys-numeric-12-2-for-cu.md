# ADR-005: `BIGINT` Identity Primary Keys & `NUMERIC(12,2)` for Currency

- **Status:** Accepted
- **Context:** High-insert tables (`stock_movements`, `order_items`, `orders`) require compact indexes and deterministic ordering.
- **Decision:** Use `BIGINT GENERATED ALWAYS AS IDENTITY` for surrogate keys and `NUMERIC(12,2)` for all monetary values (`mrp`, `selling_price`, `unit_cost`, `total_amount`).
- **Alternatives Considered:** `UUID` v4 primary keys (random distribution causes B-tree page splits and 2x index size) and `INTEGER` (risks 2.1B overflow on high-volume ledger tables).
- **Consequences:**
  - *Pros:* Sequential B-tree inserts, smaller foreign keys, exact decimal math.
  - *Cons:* Internal IDs are predictable; external APIs should expose business keys (`order_number`, `sku`, `po_number`) rather than raw surrogate IDs.
