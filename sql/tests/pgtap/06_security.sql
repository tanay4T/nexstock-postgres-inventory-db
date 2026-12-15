BEGIN;
SELECT plan(18);
SELECT tests.load_fixture();

-- 1-5: Structural RLS & SECURITY DEFINER configuration checks
SELECT policies_are('core', 'stock_levels', ARRAY['wh_read', 'admin_write'],
                    'stock_levels has expected RLS policies');
SELECT policies_are('core', 'orders', ARRAY['wh_read', 'admin_write'],
                    'orders has expected RLS policies');
SELECT policies_are('core', 'order_items', ARRAY['via_order', 'admin_write'],
                    'order_items has expected RLS policies');

SELECT ok(
  (SELECT relrowsecurity FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'core' AND c.relname = 'stock_levels'),
  'RLS is enabled on core.stock_levels'
);

SELECT ok(
  (SELECT prosecdef AND 'search_path=core, pg_temp' = ANY(COALESCE(proconfig, '{}'))
   FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'core' AND p.proname = 'place_order'),
  'place_order is SECURITY DEFINER with locked search_path'
);

-- 6-7: Role privilege checks
SELECT ok(
  has_table_privilege('nx_warehouse_clerk', 'core.stock_levels', 'SELECT')
  AND NOT has_table_privilege('nx_warehouse_clerk', 'core.stock_levels', 'INSERT'),
  'nx_warehouse_clerk has SELECT-only privilege on stock_levels (writes via SECURITY DEFINER)'
);

SELECT ok(
  has_table_privilege('nx_analyst', 'analytics.v_customers_masked', 'SELECT')
  AND NOT has_table_privilege('nx_analyst', 'core.customers', 'SELECT'),
  'nx_analyst reads masked view without full SELECT on core.customers'
);

-- 8-14: Live RLS and RBAC behavior as clerk_mumbai (must use SESSION AUTHORIZATION because helper uses session_user)
SET LOCAL SESSION AUTHORIZATION clerk_mumbai;

SELECT isnt_empty(
  format($$SELECT 1 FROM core.stock_levels WHERE warehouse_id = %s$$, tests.fx('wh_a')),
  'rule 16: clerk_mumbai sees stock at assigned store wh_a'
);

SELECT is_empty(
  format($$SELECT 1 FROM core.stock_levels WHERE warehouse_id = %s$$, tests.fx('wh_b')),
  'rule 16: clerk_mumbai sees zero rows at Delhi store wh_b'
);

SELECT throws_ok($$SELECT 1 FROM audit.change_log LIMIT 1$$,
                 '42501', NULL, 'clerk_mumbai cannot read audit.change_log');

SELECT throws_ok($$UPDATE core.products SET name = 'hacked'$$,
                 '42501', NULL, 'clerk_mumbai cannot modify core.products');

SELECT throws_ok(
  format($$INSERT INTO core.stock_levels (warehouse_id, product_id, batch_id, quantity)
           VALUES (%s, %s, %s, 99)$$, tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  '42501', NULL, 'rule 6: clerk_mumbai cannot directly mutate core.stock_levels'
);

SELECT throws_ok(
  format($$SELECT core.place_order(%s, %s, '[{"product_id": %s, "qty": 1}]'::jsonb, %s)$$,
         tests.fx('cust'), tests.fx('wh_b'), tests.fx('p_milk'), tests.fx('addr')),
  '42501', NULL, 'clerk_mumbai cannot place orders for Delhi store wh_b'
);

SELECT lives_ok(
  format($$SELECT core.place_order(%s, %s, '[{"product_id": %s, "qty": 1}]'::jsonb, %s)$$,
         tests.fx('cust'), tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('addr')),
  'control: clerk_mumbai can place an order in their own store wh_a via SECURITY DEFINER'
);

-- 15-17: Live PII column restriction & masked view as analyst_asha
SET LOCAL SESSION AUTHORIZATION analyst_asha;

SELECT throws_ok($$SELECT email FROM core.customers LIMIT 1$$,
                 '42501', NULL, 'analyst_asha is blocked from raw core.customers.email');

SELECT lives_ok($$SELECT customer_id, city FROM core.customers LIMIT 1$$,
                'analyst_asha can read non-PII customer columns (customer_id, city)');

SELECT lives_ok($$SELECT email_masked, phone_masked FROM analytics.v_customers_masked LIMIT 1$$,
                'analyst_asha can read PII-masked analytics view');

-- 18: viewer_ravi restricted strictly to analytics schema
SET LOCAL SESSION AUTHORIZATION viewer_ravi;

SELECT throws_ok($$SELECT 1 FROM core.orders LIMIT 1$$,
                 '42501', NULL, 'viewer_ravi is denied access to OLTP core.orders');

RESET SESSION AUTHORIZATION;
SELECT * FROM finish();
ROLLBACK;
