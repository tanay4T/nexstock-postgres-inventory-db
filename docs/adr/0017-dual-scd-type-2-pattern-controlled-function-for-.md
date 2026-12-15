# ADR-017: Dual SCD Type 2 Pattern (Controlled Function for Prices, Trigger for Suppliers)

- **Status:** Accepted (Phase 5)
- **Context:** Price changes come from ETL/merchandising APIs, whereas supplier master records may be updated by multiple admin paths. `core.product_prices` is now the single source of truth for `mrp` and `selling_price`.
- **Decision:** Enforce prices exclusively via `core.set_product_price(...)` (closing prior row and opening new row inside `FOR UPDATE`), and track supplier changes via `core.track_supplier_history()` trigger using `clock_timestamp()` (avoiding zero-width `tstzrange` if updated twice in one transaction). Guard both with `EXCLUDE USING gist (... tstzrange(valid_from, valid_to) WITH &&)`.
- **Consequences:**
  - *Pros:* Overlapping validity windows are structurally impossible at the DB level; point-in-time pricing (`Q18`/`Q76`) is exact.
