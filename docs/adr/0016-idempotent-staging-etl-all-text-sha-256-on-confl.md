# ADR-016: Idempotent Staging ETL (`all-TEXT` + SHA-256 + `ON CONFLICT ... IS DISTINCT FROM`)

- **Status:** Accepted (Phase 5)
- **Context:** Raw vendor CSVs contain currency symbols (`₹1,299.00`), mixed case, blank names, ragged columns, and duplicate SKUs. Failing on the first bad row loses reject diagnostics, while unconditional `DO UPDATE` rewrites unchanged rows.
- **Decision:** Land raw rows into `all-TEXT` `staging.products_raw`, quarantine ragged/invalid rows into `audit.rejected_rows`, dedupe within the file (`latest row_num wins`), upsert with `WHERE (...) IS DISTINCT FROM (...)`, track file `file_sha256` in `audit.etl_run_log`, and count inserts vs updates via `RETURNING (xmax = 0)`.
- **Consequences:**
  - *Pros:* Repeated loads insert/update zero rows; every input row is mathematically reconciled (`inserted + updated + unchanged + rejected = rows_read`).
  - *Cons:* `xmax = 0` relies on PostgreSQL MVCC tuple header internals (version-specific assumption, documented and covered by pytest).
