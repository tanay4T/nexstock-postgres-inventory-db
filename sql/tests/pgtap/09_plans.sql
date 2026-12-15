BEGIN;
SELECT plan(6);

-- 1-3: Partition pruning proof (independent of table row count)
SELECT ok(
  tests.explain_json($$SELECT count(*) FROM core.stock_movements
                       WHERE moved_at >= '2026-03-01+00' AND moved_at < '2026-04-01+00'$$) LIKE '%stock_movements_2026_03%',
  'partition pruning includes target March 2026 partition'
);

SELECT ok(
  tests.explain_json($$SELECT count(*) FROM core.stock_movements
                       WHERE moved_at >= '2026-03-01+00' AND moved_at < '2026-04-01+00'$$) NOT LIKE '%stock_movements_2026_04%',
  'partition pruning excludes April 2026 partition'
);

SELECT ok(
  tests.explain_json($$SELECT count(*) FROM core.stock_movements
                       WHERE date_trunc('month', moved_at AT TIME ZONE 'UTC') = TIMESTAMP '2026-03-01 00:00:00'$$) LIKE '%stock_movements_2026_04%',
  'control: non-sargable date_trunc scans non-target partitions'
);

-- 4-6: Verify secondary indexes CAN be chosen by planner regardless of --scale size
SET LOCAL enable_seqscan = off;

SELECT matches(
  tests.explain_json($$SELECT order_id FROM core.orders WHERE customer_id = 42 ORDER BY placed_at DESC LIMIT 10$$),
  'idx_orders_customer',
  'customer order history can use idx_orders_customer'
);

SELECT matches(
  tests.explain_json($$SELECT order_id FROM core.orders WHERE warehouse_id = 3 AND status = 'PLACED' ORDER BY placed_at LIMIT 5$$),
  'idx_orders_open',
  'picker queue can use partial index idx_orders_open'
);

SELECT matches(
  tests.explain_json($$SELECT customer_id FROM core.customers WHERE lower(email) = 'cust1@nexstock.in'$$),
  'idx_customers_email_lower',
  'case-insensitive email lookup can use expression index idx_customers_email_lower'
);

SELECT * FROM finish();
ROLLBACK;
