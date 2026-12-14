-- 006_batches_expiry.sql
-- Day 17: B-tree index on batch expiry_date for near-expiry scans (P07).

CREATE INDEX IF NOT EXISTS idx_batches_expiry
  ON core.batches (expiry_date);
