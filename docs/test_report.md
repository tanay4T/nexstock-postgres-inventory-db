# NexStock Automated Test & Mutation Report

## 1. Test Pyramid Summary (`151` pgTAP Assertions + `12` Pytest Integration Tests)

| Layer | Suite | Count | Scope & Isolation |
| --- | --- | --- | --- |
| **pgTAP Unit & Contract** | [01_schema.sql](../sql/tests/pgtap/01_schema.sql) | 26 | Schemas, tables, PKs, FKs, partitioning, drift checks, `ensure_partitions()` (`BEGIN ... ROLLBACK`) |
| **pgTAP Unit & Contract** | [02_constraints.sql](../sql/tests/pgtap/02_constraints.sql) | 20 | `CHECK`, `UNIQUE`, `ENUM`, domain, composite FK + 2 positive controls |
| **pgTAP Unit & Contract** | [03_triggers.sql](../sql/tests/pgtap/03_triggers.sql) | 15 | Stock sync trigger, negative-stock block message, `updated_at`, `audit.change_log` |
| **pgTAP Unit & Contract** | [04_workflows.sql](../sql/tests/pgtap/04_workflows.sql) | 24 | `place_order` FEFO & atomicity, `try_place_order`, near-expiry exclusion, `write_off_expired`, `receive_goods`, `process_return`, views |
| **pgTAP Unit & Contract** | [05_state_machines.sql](../sql/tests/pgtap/05_state_machines.sql) | 16 | Valid and forbidden transitions on `core.purchase_orders` and `core.orders` |
| **pgTAP Unit & Contract** | [06_security.sql](../sql/tests/pgtap/06_security.sql) | 18 | RLS policies, `SECURITY DEFINER` `search_path`, role privileges, live `clerk_mumbai` / `analyst_asha` / `viewer_ravi` isolation |
| **pgTAP Unit & Contract** | [07_etl_dq.sql](../sql/tests/pgtap/07_etl_dq.sql) | 10 | `try_numeric`, `try_date`, `staging.process_products`, `audit.run_dq_checks()` |
| **pgTAP Unit & Contract** | [08_scd2.sql](../sql/tests/pgtap/08_scd2.sql) | 10 | `core.set_product_price`, GiST exclusion constraint (`23P01`), `core.supplier_history` trigger |
| **pgTAP Plan Regression** | [09_plans.sql](../sql/tests/pgtap/09_plans.sql) | 6 | Partition pruning (`EXPLAIN FORMAT JSON`) and planner index usability (`enable_seqscan = off`) |
| **pgTAP Data Reconciliation** | [10_reconciliation.sql](../sql/tests/data/10_reconciliation.sql) | 6 | Read-only checks on seeded DB: ledger vs `stock_levels`, empty default partition, Star vs OLTP revenue, 0 critical DQ failures |
| **Pytest Integration** | [test_etl.py](../python/tests/test_etl.py) | 4 | Dirty CSV load vs manifest, SHA-256 skip, idempotency, 5,000-row dedupe, failed header, SCD2 (on throwaway `TEMPLATE nexstock` clone) |
| **Pytest Concurrency & CLI** | [test_integration.py](../python/tests/test_integration.py) | 8 | Exit code `2` threshold, `dq` pass/fail, SQL injection guard, chunked `write_off_expired(2)` real `COMMIT`s, **40-thread oversell test**, `SKIP LOCKED` pickers, `ensure_partitions()` |
| **Total** | | **163** | **151 pgTAP + 12 pytest (all passing in clean build)** |

Full traceability from Day 1 rules to tests is documented in [test_traceability.md](test_traceability.md).

---

## 2. Mutation Testing Verification (`CREATE DATABASE scratch TEMPLATE nexstock`)

Each defect below was injected into an isolated `scratch` clone database to prove the test suite catches real regressions rather than passing vacuously:

| # | Injected Mutation | Suite Run | Observed Failure |
| --- | --- | --- | --- |
| 1 | `ALTER TABLE core.product_prices DROP CONSTRAINT chk_product_prices_le_mrp;` | `02_constraints.sql` | **Failed test 2** (`rule 2: selling_price > mrp is rejected`): `caught: no exception`, `wanted: 23514` |
| 2 | `DROP TRIGGER trg_stock_movements_block_neg ON core.stock_movements;` | `03_triggers.sql` | **Failed tests 3 & 13**: raw `stock_levels_check` surfaced instead of `'Insufficient stock%'`, and `block_neg trigger attached` failed |
| 3 | Reversed `ORDER BY b.expiry_date DESC, sl.batch_id DESC` in `core.place_order` | `04_workflows.sql` | **Failed test 2** (`rule 8: FEFO`): took all 7 units from the later-expiring batch `(24070,7)` instead of `(24070,2)` + `(24069,5)` |
| 4 | `ALTER TABLE core.stock_levels DISABLE ROW LEVEL SECURITY;` | `06_security.sql` | **Failed tests 4 & 9**: `RLS is enabled` failed AND `clerk_mumbai` saw leaked stock row `(1)` from Delhi store `wh_b` |
| 5 | `ALTER FUNCTION core.place_order(INT, INT, JSONB, INT) RESET search_path;` | `06_security.sql` | **Failed test 5**: `place_order is SECURITY DEFINER with locked search_path` failed |
