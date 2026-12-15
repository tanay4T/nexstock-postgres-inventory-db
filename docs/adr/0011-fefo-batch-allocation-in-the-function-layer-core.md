# ADR-011: FEFO Batch Allocation in the Function Layer (`core.place_order`)

- **Status:** Accepted (Phase 3)
- **Context:** Business rules #8 and #9 require selling the earliest-expiring eligible batch (`expiry_date > CURRENT_DATE + 2`) and locking rows deterministically under concurrency.
- **Decision:** Implement FEFO splitting and deterministic `ORDER BY product_id` row locking (`FOR UPDATE OF sl`) inside `core.place_order(...)` rather than inside an `order_items` trigger.
- **Alternatives Considered:** Trigger on `order_items` to allocate batches automatically.
- **Consequences:**
  - *Pros:* One order line requesting 10 units can cleanly split across two batches (`4 + 6`) as two `order_items` + two `stock_movements` rows inside a single atomic transaction, with zero hidden trigger recursion.
  - *Cons:* Callers must place orders through `core.place_order` / `core.try_place_order` rather than raw `INSERT INTO core.orders`.
