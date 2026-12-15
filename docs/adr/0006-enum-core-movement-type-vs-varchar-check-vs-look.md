# ADR-006: `ENUM` (`core.movement_type`) vs `VARCHAR` + `CHECK` vs Lookup Tables

- **Status:** Accepted (Updated in Phase 2)
- **Context:** Categorical domains differ in how often they change: ledger accounting movement types (`PURCHASE_RECEIPT`, `SALE`, `RETURN`, `TRANSFER_IN`, `TRANSFER_OUT`, `WASTAGE`, `ADJUSTMENT`) are fixed by double-entry/inventory rules, whereas order/PO workflows or payment instruments may evolve.
- **Decision:** Use a native PostgreSQL `ENUM` (`core.movement_type`) for the 7 fixed ledger movement types (4-byte storage on 1M+ rows), and `VARCHAR(N)` + `CHECK` constraints for workflow statuses (`orders.status`, `purchase_orders.status`, `payment_method`), reserving lookup tables for user-editable entities with metadata (`categories`, `brands`).
- **Alternatives Considered:** Lookup tables with foreign keys everywhere (adds unnecessary join overhead on 1M-row ledger scans) or `ENUM` everywhere (harder to retire values via `ALTER TYPE`).
- **Consequences:**
  - *Pros:* Compact 4-byte `movement_type` on 1M+ rows, type-safe SQL, and flexible `CHECK` evolution for order/PO statuses.
  - *Cons:* Removing or renaming an `ENUM` value requires creating a replacement type; acceptable because accounting movement types are fixed.
