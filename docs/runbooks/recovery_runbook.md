# Day 26: NexStock Backup, Restore & Point-in-Time Recovery (PITR) Runbook

---

## 1. Measured Recovery Objectives & Drill Metrics

| Metric | Measured Value | Notes |
| --- | --- | --- |
| Logical dump (`pg_dump -Fc -Z 6`) | **`4.95 s`**, **`37 MB`** | Compressed custom-format archive (`nexstock.dump`) |
| Parallel directory dump (`pg_dump -Fd -j 4`) | **`37 MB`** | Supports parallel restore & single-table extraction |
| Cluster globals dump (`pg_dumpall --globals-only`) | **`4.0 KB`** | Required for `nx_*` login/group roles (omitted by `pg_dump`) |
| Logical restore (`pg_restore -j 4 --exit-on-error`) | **`2.91 s`** | Followed by `vacuumdb --analyze-only` |
| Physical base backup (`pg_basebackup -Fp -X stream`) | **`1.47 s`**, **`556 MB`** | Verified cleanly via `pg_verifybackup` |
| **RTO** (Recovery Time Objective — PITR start → promoted & writable) | **`3.87 s`** | Isolated container `nexstock_pitr` on port `5433` |
| **RPO** (Recovery Point Objective — max uncommitted/unarchived window) | **`<= 60 s`** | Enforced by `archive_timeout = 60` + continuous WAL archiving |

---

## 2. Backup Schedule & Retention Policy

| Backup Type | Frequency | Retention | Storage & Off-Host Rule |
| --- | --- | --- | --- |
| Continuous WAL archiving (`archive_mode = on`) | Every WAL fill or `60s` (`archive_timeout = 60`) | Pruned after weekly base backup (`pg_archivecleanup`) | Replicated off-host (never solely on the DB disk) |
| Logical dump (`pg_dump -Fc` + `globals.sql`) | Daily (02:00 IST) | 7 daily + 4 weekly | Encrypted & synced to object storage |
| Physical base backup (`pg_basebackup` + `pg_verifybackup`) | Weekly (Sunday 03:00 IST) | 4 weeks | Synced to separate region/bucket |

---

## 3. Disaster Scenarios & Recovery Procedures

| Scenario | Recovery Action | Script / Command |
| --- | --- | --- |
| **Accidental single-table drop / corruption** | Extract one table from custom dump into staging/temp or target table | `pg_restore -U nexstock -d nexstock -n core -t products /backups/nexstock.dump` |
| **Accidental DML (`TRUNCATE` / `UPDATE` without `WHERE`)** | Run PITR into isolated container targeting named restore point or timestamp prior to mistake; never overwrite production volume in place | `scripts/pitr_restore.sh <restore_point_name>` |
| **Total host/cluster failure** | Restore latest `pg_basebackup` + replay archived WAL to latest segment, or initialize fresh cluster with `globals.sql` + `pg_restore` | `psql -f /backups/globals.sql && pg_restore -j 4 ...` |
| **Corrupted backup file** | Caught immediately during `pg_verifybackup` or automated `scripts/verify_restore.sh` drill | Alert on non-zero exit and re-run backup |

---

## 4. Mandatory Verification Checklist (Post-Restore)

1. Load `globals.sql` before `pg_restore` on any fresh cluster so role `GRANT` statements succeed without `"role does not exist"` errors.
2. Run `vacuumdb -U nexstock -d <restored_db> --analyze-only` (planner statistics are not stored in `pg_dump`).
3. Diff row counts across all `core`, `audit`, and `analytics` tables between source and restored DB (`scripts/verify_restore.sh`).
4. Verify policies (`SELECT count(*) FROM pg_policies;` = `10`), functions (`\df core.*`), triggers, and `sql/tests/sanity.sql`.

---

## 5. Live Drill Test Log (2026-12-14)

- **WAL Archiver Check:** `SELECT pg_switch_wal();` → `archived_count = 56`, `last_archived_wal = 000000010000000000000038`.
- **Logical Restore Verification (`nexstock_restore`):** `pg_restore -j 4` completed in `2.91 s`; automated diff across all `core`, `audit`, and `analytics` tables confirmed **100% row-count match** and `10` RLS policies intact.
- **PITR Drill (`before_disaster_v2`, LSN `0/543EF110`):**
  1. Created `lab.pitr_canary`, inserted `'before restore point'`, recorded `150,000` orders and `57,262` `stock_levels`.
  2. Marked `pg_create_restore_point('before_disaster_v2')`.
  3. Inserted `'after restore point'` and executed `TRUNCATE core.stock_levels;` (`0` rows remaining), followed by `pg_switch_wal()`.
  4. Executed isolated PITR restore (`nexstock_pitr` on port `5433` with `nexstock_pgarchive:/archive:ro` and archiving **disabled**).
  5. Container promoted and accepted writes in **`3.87 s`**.
  6. Verified on port `5433`: `core.stock_levels = 57,262`, `core.orders = 150,000`, and `lab.pitr_canary` contained **only** row `1` (`'before restore point'`).
