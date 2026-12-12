-- 002_types_domains.sql
-- Shared domains and enum types for NexStock core schema.

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_type t
    JOIN pg_namespace n ON n.oid = t.typnamespace
    WHERE n.nspname = 'core' AND t.typname = 'money_inr'
  ) THEN
    CREATE DOMAIN core.money_inr AS NUMERIC(12,2) CHECK (VALUE >= 0);
  END IF;
END $$;
COMMENT ON DOMAIN core.money_inr IS 'Non-negative Indian Rupee monetary amount with 2 decimal places.';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_type t
    JOIN pg_namespace n ON n.oid = t.typnamespace
    WHERE n.nspname = 'core' AND t.typname = 'movement_type'
  ) THEN
    CREATE TYPE core.movement_type AS ENUM (
      'PURCHASE_RECEIPT',
      'SALE',
      'RETURN',
      'TRANSFER_IN',
      'TRANSFER_OUT',
      'WASTAGE',
      'ADJUSTMENT'
    );
  END IF;
END $$;
COMMENT ON TYPE core.movement_type IS 'Fixed inventory ledger movement types driving signed quantities.';
