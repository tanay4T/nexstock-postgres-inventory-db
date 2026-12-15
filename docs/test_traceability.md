# NexStock Business Rule Traceability Matrix

Every business rule defined on Day 1 ([docs/01_requirements.md](01_requirements.md)) is enforced at the database layer and proven by automated `pgTAP` and `pytest` assertions.

| # | Business Rule | Enforced By | Proven In |
| --- | --- | --- | --- |
| 1 | Every product belongs to one leaf category (arbitrary depth) | `core.categories` self-FK, `core.v_category_paths`, `staging.process_products` | `07_etl_dq.sql` |
| 2 | Unique SKU, selling price ≤ MRP | `uq_products_sku`, `chk_product_prices_le_mrp` | `02_constraints.sql`, `07_etl_dq.sql`, `08_scd2.sql` |
| 3 | Stock tracked per warehouse, product, batch | `core.stock_levels` PK `(warehouse_id, product_id, batch_id)` | `01_schema.sql` |
| 4 | Batch expiry strictly after manufacture date | `chk_batches_expiry_after_mfg` | `02_constraints.sql` |
| 5 | Stock quantity never negative | `stock_levels` `CHECK (quantity >= 0)`, `trg_stock_movements_block_neg` | `02_constraints.sql`, `03_triggers.sql`, `test_no_oversell_40_threads_15_units` |
| 6 | Every stock change appends a `stock_movements` ledger row | `trg_stock_movements_sync_levels`, clerk `INSERT` revoke | `03_triggers.sql`, `06_security.sql`, `10_reconciliation.sql` |
| 7 | Fixed movement types and signed quantities | `core.movement_type` ENUM, `chk_stock_movements_signed_qty` | `02_constraints.sql` |
| 8 | Sales pick earliest-expiring batch first (FEFO) | `core.place_order` (`ORDER BY b.expiry_date ASC, sl.batch_id ASC`) | `04_workflows.sql` |
| 9 | Batches within 2 days of expiry are unsellable and written off | `core.place_order` (`expiry_date > CURRENT_DATE + 2`), `core.write_off_expired` | `04_workflows.sql`, `test_chunked_write_off_expired_real_commits` |
| 10 | PO follows fixed state machine (`DRAFT -> APPROVED -> PARTIALLY_RECEIVED -> RECEIVED` / `CANCELLED`) | `trg_po_status_transition` | `05_state_machines.sql` |
| 11 | Received quantity ≤ 105% of ordered quantity | `chk_po_items_tolerance`, `core.receive_goods` | `02_constraints.sql`, `04_workflows.sql` |
| 12 | Order follows fixed state machine (`PLACED -> PACKED -> OUT_FOR_DELIVERY -> DELIVERED` / `CANCELLED`) | `trg_order_status_transition` | `05_state_machines.sql` |
| 13 | Order placement requires sufficient eligible stock atomically | `core.place_order` (`FOR UPDATE OF sl`), `core.try_place_order` | `04_workflows.sql`, `test_no_oversell_40_threads_15_units` |
| 14 | Returns restricted to returnable categories within window | `core.process_return` | `04_workflows.sql` |
| 15 | Stock below reorder level surfaces reorder alert | `core.v_reorder_alerts` | `04_workflows.sql` |
| 16 | Store clerks see only their assigned warehouse data | RLS (`wh_read`, `via_order`) + `core.visible_warehouses()` (`session_user`) | `06_security.sql` |
| 17 | Price & supplier changes preserve full history | `core.product_prices` + `core.set_product_price`, `core.supplier_history` + trigger | `08_scd2.sql`, `test_scd2_price_and_supplier_history` |
