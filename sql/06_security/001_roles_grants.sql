-- 001_roles_grants.sql
-- Day 24: RBAC group roles, login roles (passwords set via python/apply_security.py from .env),
-- PUBLIC hardening, and least-privilege grants.

DO $$
DECLARE
  r TEXT;
BEGIN
  FOREACH r IN ARRAY ARRAY['nx_admin', 'nx_analyst', 'nx_warehouse_clerk', 'nx_readonly'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN', r);
    END IF;
  END LOOP;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'admin_sam') THEN
    CREATE ROLE admin_sam LOGIN IN ROLE nx_admin;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'analyst_asha') THEN
    CREATE ROLE analyst_asha LOGIN IN ROLE nx_analyst;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clerk_mumbai') THEN
    CREATE ROLE clerk_mumbai LOGIN IN ROLE nx_warehouse_clerk CONNECTION LIMIT 5;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clerk_delhi') THEN
    CREATE ROLE clerk_delhi LOGIN IN ROLE nx_warehouse_clerk CONNECTION LIMIT 5;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'viewer_ravi') THEN
    CREATE ROLE viewer_ravi LOGIN IN ROLE nx_readonly;
  END IF;
END $$;

ALTER ROLE analyst_asha SET default_transaction_read_only = on;
ALTER ROLE clerk_mumbai SET statement_timeout = '30s';
ALTER ROLE clerk_delhi  SET statement_timeout = '30s';

-- Harden PUBLIC defaults
REVOKE ALL ON DATABASE nexstock FROM PUBLIC;
GRANT CONNECT ON DATABASE nexstock TO nx_admin, nx_analyst, nx_warehouse_clerk, nx_readonly;

ALTER DEFAULT PRIVILEGES FOR ROLE nexstock REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA core FROM PUBLIC;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA audit FROM PUBLIC;
REVOKE EXECUTE ON ALL PROCEDURES IN SCHEMA core FROM PUBLIC;
REVOKE EXECUTE ON ALL PROCEDURES IN SCHEMA staging FROM PUBLIC;

-- 1. nx_admin: full operational, audit, staging, and analytics privileges
GRANT USAGE ON SCHEMA core, analytics, audit, staging TO nx_admin;
GRANT ALL ON ALL TABLES IN SCHEMA core, audit, analytics, staging TO nx_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA core, audit, analytics, staging TO nx_admin;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA core, audit, analytics, staging TO nx_admin;
GRANT EXECUTE ON ALL PROCEDURES IN SCHEMA core, staging TO nx_admin;

-- 2. nx_analyst: catalogue, suppliers, analytics + column-level non-PII customers
GRANT USAGE ON SCHEMA core, analytics TO nx_analyst;
GRANT SELECT ON ALL TABLES IN SCHEMA analytics TO nx_analyst;
GRANT SELECT ON
  core.products, core.categories, core.brands, core.warehouses,
  core.product_prices, core.suppliers, core.supplier_products, core.supplier_history
TO nx_analyst;
GRANT SELECT (customer_id, city, created_at) ON core.customers TO nx_analyst;

-- 3. nx_warehouse_clerk: read catalogue + RLS-filtered warehouse tables + execute workflow functions only
GRANT USAGE ON SCHEMA core TO nx_warehouse_clerk;
GRANT SELECT ON
  core.products, core.categories, core.brands, core.warehouses, core.batches, core.product_prices,
  core.stock_levels, core.stock_movements, core.orders, core.order_items, core.wastage_records,
  core.v_current_stock, core.v_reorder_alerts, core.v_expiring_batches, core.v_order_summary
TO nx_warehouse_clerk;
GRANT EXECUTE ON FUNCTION
  core.fn_stock_on_hand(INT, INT),
  core.fn_days_to_expiry(INT),
  core.fn_suggest_reorder(INT),
  core.search_products(TEXT, INT),
  core.place_order(INT, INT, JSONB, INT),
  core.try_place_order(INT, INT, JSONB, INT),
  core.receive_goods(BIGINT, JSONB, INT, TEXT),
  core.process_return(BIGINT, INT, TEXT)
TO nx_warehouse_clerk;

-- 4. nx_readonly: analytics schema only
GRANT USAGE ON SCHEMA analytics TO nx_readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA analytics TO nx_readonly;
