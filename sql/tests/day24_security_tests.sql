-- day24_security_tests.sql
-- Verifies RBAC, RLS isolation (clerk_mumbai vs superuser), masking, default-deny, and EXPLAIN policy filter.

-- 1. Test as clerk_mumbai (warehouse_id = 2 only)
SET SESSION AUTHORIZATION clerk_mumbai;

DO $$
DECLARE
  v_whs  INT[];
  v_view INT[];
BEGIN
  SELECT array_agg(DISTINCT warehouse_id ORDER BY warehouse_id) INTO v_whs
  FROM core.stock_levels;
  IF v_whs <> ARRAY[2] THEN
    RAISE EXCEPTION 'FAIL: clerk_mumbai saw warehouses % instead of [2]', v_whs;
  END IF;

  SELECT array_agg(DISTINCT warehouse_id ORDER BY warehouse_id) INTO v_view
  FROM core.v_current_stock;
  IF v_view <> ARRAY[2] THEN
    RAISE EXCEPTION 'FAIL: clerk_mumbai v_current_stock saw % instead of [2]', v_view;
  END IF;

  BEGIN
    PERFORM * FROM audit.change_log LIMIT 1;
    RAISE EXCEPTION 'FAIL: clerk_mumbai read audit.change_log';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS [Sec 1]: clerk_mumbai blocked from audit.change_log';
  END;

  BEGIN
    UPDATE core.products SET name = 'hacked' WHERE product_id = 1;
    RAISE EXCEPTION 'FAIL: clerk_mumbai updated core.products';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS [Sec 2]: clerk_mumbai blocked from updating core.products';
  END;

  BEGIN
    PERFORM core.place_order(1, 3, '[{"product_id":1,"qty":1}]'::jsonb);
    RAISE EXCEPTION 'FAIL: clerk_mumbai placed order in warehouse 3';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS [Sec 3]: clerk_mumbai blocked from warehouse 3 in place_order';
  END;
END $$;

EXPLAIN (COSTS OFF)
SELECT COUNT(*) FROM core.stock_movements WHERE moved_at >= TIMESTAMPTZ '2026-11-01+00';

RESET SESSION AUTHORIZATION;

-- 2. Test as analyst_asha (column-level non-PII + masked view)
SET SESSION AUTHORIZATION analyst_asha;

DO $$
DECLARE
  v_masked_cnt BIGINT;
  v_city_cnt   BIGINT;
BEGIN
  SELECT COUNT(*) INTO v_masked_cnt FROM analytics.v_customers_masked;
  SELECT COUNT(*) INTO v_city_cnt   FROM core.customers;
  IF v_masked_cnt = 0 OR v_city_cnt = 0 THEN
    RAISE EXCEPTION 'FAIL: analyst_asha could not query masked view or customer cities';
  END IF;

  BEGIN
    EXECUTE 'SELECT email FROM core.customers LIMIT 1';
    RAISE EXCEPTION 'FAIL: analyst_asha read core.customers.email directly';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS [Sec 4]: analyst_asha blocked from core.customers.email; masked view OK (% rows)', v_masked_cnt;
  END;
END $$;

RESET SESSION AUTHORIZATION;

-- 3. Default-deny test: role with SELECT on stock_levels but NO user_warehouse_access entry sees 0 rows
BEGIN;
CREATE ROLE nx_no_policy_test NOLOGIN;
GRANT USAGE ON SCHEMA core TO nx_no_policy_test;
GRANT SELECT ON core.stock_levels TO nx_no_policy_test;
GRANT EXECUTE ON FUNCTION core.visible_warehouses() TO nx_no_policy_test;

SET LOCAL SESSION AUTHORIZATION nx_no_policy_test;
DO $$
DECLARE v_cnt BIGINT;
BEGIN
  SELECT COUNT(*) INTO v_cnt FROM core.stock_levels;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: unmapped role saw % rows under RLS', v_cnt;
  END IF;
  RAISE NOTICE 'PASS [Sec 5]: Default-deny RLS returned 0 rows for unmapped role.';
END $$;
ROLLBACK;
