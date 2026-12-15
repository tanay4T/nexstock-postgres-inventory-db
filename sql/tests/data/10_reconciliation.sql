BEGIN;
SELECT plan(6);

-- 1. Rule 6: 100% ledger reconciliation with stock_levels
SELECT is_empty(
  $$SELECT 1
    FROM (
      SELECT warehouse_id, product_id, batch_id, sum(quantity) AS q
      FROM core.stock_movements
      GROUP BY 1, 2, 3
    ) m
    FULL OUTER JOIN core.stock_levels s USING (warehouse_id, product_id, batch_id)
    WHERE COALESCE(m.q, 0) <> COALESCE(s.quantity, 0)$$,
  'ledger reconciles 100% with core.stock_levels'
);

-- 2. Rule 5: zero negative balances
SELECT is_empty(
  $$SELECT 1 FROM core.stock_levels WHERE quantity < 0$$,
  'no negative quantities exist in core.stock_levels'
);

-- 3. Partition coverage: default partition stays empty
SELECT is(
  (SELECT count(*) FROM core.stock_movements_default),
  0::bigint,
  'core.stock_movements_default partition is empty'
);

-- 4. Star schema revenue ties out to OLTP DELIVERED orders
SELECT is(
  (SELECT COALESCE(SUM(revenue), 0)::numeric(14,2) FROM analytics.fact_sales),
  (SELECT COALESCE(SUM(oi.quantity * oi.unit_price), 0)::numeric(14,2)
   FROM core.order_items oi
   INNER JOIN core.orders o ON o.order_id = oi.order_id
   WHERE o.status = 'DELIVERED'),
  'analytics.fact_sales revenue equals OLTP DELIVERED revenue'
);

-- 5. All 15 DQ checks execute cleanly
SELECT lives_ok(
  $$SELECT audit.run_dq_checks()$$,
  'audit.run_dq_checks() executes cleanly'
);

-- 6. Zero critical DQ rules have failing rows
SELECT is_empty(
  $$SELECT r.rule_id, r.description, l.failing_rows
    FROM audit.dq_rules r
    JOIN audit.v_dq_latest l USING (rule_id)
    WHERE r.severity = 'critical' AND l.failing_rows > 0$$,
  'zero critical DQ rules report failing rows'
);

SELECT * FROM finish();
ROLLBACK;
