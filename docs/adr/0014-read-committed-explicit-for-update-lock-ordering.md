# ADR-014: `READ COMMITTED` + Explicit `FOR UPDATE` Lock Ordering for `core.place_order`

- **Status:** Accepted (Phase 4)
- **Context:** Choosing an isolation level for `core.place_order` trades off serialization retries against concurrency correctness.
- **Decision:** Keep PostgreSQL's default `READ COMMITTED` combined with deterministic `ORDER BY product_id` + `SELECT ... FOR UPDATE OF sl` FEFO batch locking inside `core.place_order`, rather than running every checkout under `SERIALIZABLE`.
- **Alternatives Considered:** `SERIALIZABLE` with client-side retry loops on every order (causes frequent `40001` aborts on hot Zipfian SKUs, as seen in our 20-thread test requiring 29 retries).
- **Consequences:**
  - *Pros:* Zero `40001` retry storms, zero deadlocks under opposite-order baskets, and verified **0 oversells** across 50 concurrent threads (`20` units → `20` succeeded, `30` failed cleanly).
  - *Cons:* Requires all stock-consuming code paths to go through `place_order` (or respect `product_id` lock ordering) to guarantee deadlock freedom.
