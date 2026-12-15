# ADR-020: Hybrid Backup Strategy (`pg_dump` + `pg_basebackup` + Continuous WAL Archiving)

- **Status:** Accepted (Phase 5)
- **Context:** `pg_dump` enables portable single-table recovery but cannot recover to a point between nightly dumps; `pg_basebackup` + WAL archiving enables PITR.
- **Decision:** Combine daily `pg_dump -Fc` + `pg_dumpall --globals-only` with weekly `pg_basebackup` and `archive_mode = on` (`archive_timeout = 60`). Restores run into an isolated container (`nexstock_pitr`, archiving disabled) verified via `pg_is_in_recovery() = false`.
- **Consequences:**
  - *Pros:* Verified **RPO `<= 60s`** and **RTO `3.87s`** on a 378 MB cluster (`556 MB` base backup, `37 MB` compressed dump).
