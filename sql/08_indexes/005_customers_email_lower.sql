-- 005_customers_email_lower.sql
-- Day 17: Expression index matching lower(email) lookups (P08).

CREATE INDEX IF NOT EXISTS idx_customers_email_lower
  ON core.customers (lower(email));
