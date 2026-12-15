# ADR-007: Database-Enforced State Machines, FEFO Locking & RLS

- **Status:** Accepted
- **Context:** Multiple concurrent checkouts, pickers, and store managers interact with the same inventory. Application code alone cannot guarantee zero negative stock or tenant isolation across ad-hoc SQL/BI tools.
- **Decision:** Enforce PO/Order state transitions, MRP ceiling, 2-day expiry block, and FEFO allocation (`FOR UPDATE SKIP LOCKED`) inside PostgreSQL triggers/procedures, and enforce dark-store isolation (`warehouse_id`) via **Row-Level Security (RLS)** mapped to `core.employees.db_username`.
- **Consequences:**
  - *Pros:* Data invariants hold regardless of which client, ETL job, or SQL console connects.
  - *Cons:* Higher complexity in SQL functions/triggers, requiring disciplined `pgTAP` unit tests for every rule.
