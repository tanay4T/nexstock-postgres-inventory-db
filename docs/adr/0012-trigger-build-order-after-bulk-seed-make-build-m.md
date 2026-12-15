# ADR-012: Trigger Build Order After Bulk Seed (`make build` -> `make seed` -> `make triggers`)

- **Status:** Accepted (Phase 3)
- **Context:** Phase 2's `seed_data.py` loads 1,000,000 `stock_movements` via `COPY` and computes `core.stock_levels` directly via `GROUP BY`. If `trg_stock_movements_sync_levels` is active during bulk loading, every row fires an extra row-level trigger and double-counts `stock_levels` (or blocks on `FOR UPDATE`).
- **Decision:** Keep DDL (`sql/01_schema/`), post-load indexes (`sql/02_constraints/`), views (`sql/05_views/`), functions (`sql/03_functions/`), and triggers (`sql/04_triggers/`) in separate ordered phases so `seed_data.py` runs *before* secondary indexes and triggers are attached.
- **Consequences:**
  - *Pros:* Bulk seeding 1M rows completes in ~50s, secondary indexes build in a single sequential pass, and `stock_levels` reconciles 100% with the ledger on fresh-clone builds.
  - *Cons:* Build scripts (`Makefile`, `scripts/run_phase3.ps1`) must strictly preserve this step ordering.
