# ADR-008: Signed Quantities in `core.stock_movements`

- **Status:** Accepted
- **Context:** Inventory movements represent both inflows (`PURCHASE_RECEIPT`, `RETURN`, `TRANSFER_IN`) and outflows (`SALE`, `TRANSFER_OUT`, `WASTAGE`), plus corrections (`ADJUSTMENT`). Storing unsigned quantities forces every balance query to inspect `movement_type` with a `CASE` expression.
- **Decision:** Store `quantity` as a signed `INT` (positive = inbound, negative = outbound) guarded by a table-level `CHECK` constraint pairing each `core.movement_type` with its allowed sign (`> 0`, `< 0`, or `<> 0` for `ADJUSTMENT`).
- **Alternatives Considered:** Unsigned `quantity > 0` relying on `CASE WHEN movement_type IN (...) THEN quantity ELSE -quantity END`.
- **Consequences:**
  - *Pros:* Current stock balance and running totals reduce to a single `SUM(quantity)` across 1M+ rows; impossible to accidentally record a positive `SALE` or negative `PURCHASE_RECEIPT`.
  - *Cons:* Reporting gross outflow volumes requires `ABS(SUM(quantity))` when displaying positive unit counts.
