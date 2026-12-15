# Architecture Decision Records (ADRs)

| ID | Decision | File |
| --- | --- | --- |
| ADR-001 | Immutable `stock_movements` Ledger + Synchronized `stock_levels` Projection | [0001-immutable-stock-movements-ledger-synchronized-st.md](0001-immutable-stock-movements-ledger-synchronized-st.md) |
| ADR-002 | Monthly `RANGE` Partitioning on `core.stock_movements` | [0002-monthly-range-partitioning-on-core-stock-movemen.md](0002-monthly-range-partitioning-on-core-stock-movemen.md) |
| ADR-003 | SCD Type 2 History for Prices & Supplier Costs + Order-Line Snapshots | [0003-scd-type-2-history-for-prices-supplier-costs-ord.md](0003-scd-type-2-history-for-prices-supplier-costs-ord.md) |
| ADR-004 | Adjacency List + Recursive CTEs for `core.categories` | [0004-adjacency-list-recursive-ctes-for-core-categorie.md](0004-adjacency-list-recursive-ctes-for-core-categorie.md) |
| ADR-005 | `BIGINT` Identity Primary Keys & `NUMERIC(12,2)` for Currency | [0005-bigint-identity-primary-keys-numeric-12-2-for-cu.md](0005-bigint-identity-primary-keys-numeric-12-2-for-cu.md) |
| ADR-006 | `ENUM` (`core.movement_type`) vs `VARCHAR` + `CHECK` vs Lookup Tables | [0006-enum-core-movement-type-vs-varchar-check-vs-look.md](0006-enum-core-movement-type-vs-varchar-check-vs-look.md) |
| ADR-007 | Database-Enforced State Machines, FEFO Locking & RLS | [0007-database-enforced-state-machines-fefo-locking-rl.md](0007-database-enforced-state-machines-fefo-locking-rl.md) |
| ADR-008 | Signed Quantities in `core.stock_movements` | [0008-signed-quantities-in-core-stock-movements.md](0008-signed-quantities-in-core-stock-movements.md) |
| ADR-009 | Monthly Partition Boundary (`RANGE (moved_at)`) and Composite Primary Key | [0009-monthly-partition-boundary-range-moved-at-and-co.md](0009-monthly-partition-boundary-range-moved-at-and-co.md) |
| ADR-010 | Derived `core.stock_levels` Cache Maintained Exclusively via Ledger Trigger | [0010-derived-core-stock-levels-cache-maintained-exclu.md](0010-derived-core-stock-levels-cache-maintained-exclu.md) |
| ADR-011 | FEFO Batch Allocation in the Function Layer (`core.place_order`) | [0011-fefo-batch-allocation-in-the-function-layer-core.md](0011-fefo-batch-allocation-in-the-function-layer-core.md) |
| ADR-012 | Trigger Build Order After Bulk Seed (`make build` -> `make seed` -> `make triggers`) | [0012-trigger-build-order-after-bulk-seed-make-build-m.md](0012-trigger-build-order-after-bulk-seed-make-build-m.md) |
| ADR-013 | Targeted Secondary Index Set (Partial, Covering, Composite, Expression) Over Blanket Indexing | [0013-targeted-secondary-index-set-partial-covering-co.md](0013-targeted-secondary-index-set-partial-covering-co.md) |
| ADR-014 | `READ COMMITTED` + Explicit `FOR UPDATE` Lock Ordering for `core.place_order` | [0014-read-committed-explicit-for-update-lock-ordering.md](0014-read-committed-explicit-for-update-lock-ordering.md) |
| ADR-015 | Aggressive Autovacuum Scale Factor (`0.02`) on `core.stock_levels` | [0015-aggressive-autovacuum-scale-factor-0-02-on-core-.md](0015-aggressive-autovacuum-scale-factor-0-02-on-core-.md) |
| ADR-016 | Idempotent Staging ETL (`all-TEXT` + SHA-256 + `ON CONFLICT ... IS DISTINCT FROM`) | [0016-idempotent-staging-etl-all-text-sha-256-on-confl.md](0016-idempotent-staging-etl-all-text-sha-256-on-confl.md) |
| ADR-017 | Dual SCD Type 2 Pattern (Controlled Function for Prices, Trigger for Suppliers) | [0017-dual-scd-type-2-pattern-controlled-function-for-.md](0017-dual-scd-type-2-pattern-controlled-function-for-.md) |
| ADR-018 | Warehouse Row-Level Security with `session_user` & `SECURITY DEFINER` Workflows | [0018-warehouse-row-level-security-with-session-user-s.md](0018-warehouse-row-level-security-with-session-user-s.md) |
| ADR-019 | Dimensional Star Schema with Three Fact Grains & Monthly Inventory Snapshots | [0019-dimensional-star-schema-with-three-fact-grains-m.md](0019-dimensional-star-schema-with-three-fact-grains-m.md) |
| ADR-020 | Hybrid Backup Strategy (`pg_dump` + `pg_basebackup` + Continuous WAL Archiving) | [0020-hybrid-backup-strategy-pg-dump-pg-basebackup-con.md](0020-hybrid-backup-strategy-pg-dump-pg-basebackup-con.md) |
