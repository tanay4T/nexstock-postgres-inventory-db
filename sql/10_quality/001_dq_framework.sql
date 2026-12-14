-- 001_dq_framework.sql
-- Day 22 Part A: Rule-driven Data Quality framework (15 rules across all 6 DQ dimensions).

CREATE TABLE IF NOT EXISTS audit.dq_rules (
  rule_id          INT PRIMARY KEY,
  table_name       TEXT NOT NULL,
  dimension        TEXT NOT NULL CHECK (dimension IN (
    'completeness', 'uniqueness', 'validity', 'consistency', 'integrity', 'timeliness'
  )),
  severity         TEXT NOT NULL CHECK (severity IN ('critical', 'warning')),
  description      TEXT NOT NULL,
  failing_rows_sql TEXT NOT NULL
);

COMMENT ON TABLE audit.dq_rules IS 'Catalog of declarative SQL data-quality rules across 6 dimensions (admin write-only trust boundary).';

CREATE TABLE IF NOT EXISTS audit.dq_results (
  result_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  run_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  rule_id      INT NOT NULL REFERENCES audit.dq_rules(rule_id),
  failing_rows BIGINT NOT NULL,
  total_rows   BIGINT NOT NULL
);

CREATE OR REPLACE FUNCTION audit.run_dq_checks()
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
  r       RECORD;
  v_fail  BIGINT;
  v_total BIGINT;
BEGIN
  FOR r IN SELECT * FROM audit.dq_rules ORDER BY rule_id LOOP
    EXECUTE r.failing_rows_sql INTO v_fail;
    EXECUTE format('SELECT count(*) FROM %s', r.table_name) INTO v_total;
    INSERT INTO audit.dq_results (rule_id, failing_rows, total_rows)
    VALUES (r.rule_id, v_fail, v_total);
  END LOOP;
END;
$$;

CREATE OR REPLACE VIEW audit.v_dq_latest AS
SELECT DISTINCT ON (rule_id)
  result_id, run_at, rule_id, failing_rows, total_rows
FROM audit.dq_results
ORDER BY rule_id, run_at DESC, result_id DESC;

CREATE OR REPLACE VIEW audit.v_dq_score AS
SELECT
  r.table_name,
  COUNT(*) AS rules,
  COUNT(*) FILTER (WHERE l.failing_rows > 0) AS rules_failing,
  ROUND(100.0 * AVG(1.0 - COALESCE(l.failing_rows::numeric / NULLIF(l.total_rows, 0), 0)), 2) AS quality_pct
FROM audit.dq_rules r
INNER JOIN audit.v_dq_latest l USING (rule_id)
GROUP BY r.table_name;

-- 15 Data-Quality Rules covering all 6 dimensions
INSERT INTO audit.dq_rules (rule_id, table_name, dimension, severity, description, failing_rows_sql)
VALUES
  (1, 'core.customers', 'validity', 'warning',
   'Email not in a valid format',
   $$SELECT count(*) FROM core.customers WHERE email IS NOT NULL AND email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'$$),
  (2, 'core.customers', 'completeness', 'critical',
   'Customer missing full_name or phone',
   $$SELECT count(*) FROM core.customers WHERE btrim(coalesce(full_name,'')) = '' OR btrim(coalesce(phone,'')) = ''$$),
  (3, 'core.customers', 'uniqueness', 'critical',
   'Duplicate customer phone numbers',
   $$SELECT coalesce(sum(cnt - 1), 0) FROM (SELECT count(*) AS cnt FROM core.customers GROUP BY phone HAVING count(*) > 1) d$$),
  (4, 'core.batches', 'consistency', 'critical',
   'Expiry date not strictly after manufacture date',
   $$SELECT count(*) FROM core.batches WHERE expiry_date <= mfg_date$$),
  (5, 'core.stock_levels', 'consistency', 'critical',
   'stock_levels differs from stock_movements ledger sum',
   $$SELECT count(*) FROM (
       SELECT warehouse_id, product_id, batch_id, sum(quantity) AS q
       FROM core.stock_movements GROUP BY 1,2,3
     ) m
     FULL OUTER JOIN core.stock_levels s USING (warehouse_id, product_id, batch_id)
     WHERE coalesce(m.q, 0) <> coalesce(s.quantity, 0)$$ ),
  (6, 'core.stock_levels', 'validity', 'critical',
   'Negative stock quantity or reserved_quantity exceeding on-hand',
   $$SELECT count(*) FROM core.stock_levels WHERE quantity < 0 OR reserved_quantity < 0 OR reserved_quantity > quantity$$),
  (7, 'core.orders', 'completeness', 'critical',
   'Non-cancelled order has zero order_items',
   $$SELECT count(*) FROM core.orders o WHERE o.status <> 'CANCELLED' AND NOT EXISTS (SELECT 1 FROM core.order_items oi WHERE oi.order_id = o.order_id)$$ ),
  (8, 'core.orders', 'integrity', 'critical',
   'Delivered order has no payment record',
   $$SELECT count(*) FROM core.orders o WHERE o.status = 'DELIVERED' AND NOT EXISTS (SELECT 1 FROM core.payments p WHERE p.order_id = o.order_id)$$ ),
  (9, 'core.products', 'completeness', 'critical',
   'Active product missing a current SCD Type 2 price version',
   $$SELECT count(*) FROM core.products p WHERE p.is_active AND NOT EXISTS (SELECT 1 FROM core.product_prices pp WHERE pp.product_id = p.product_id AND pp.valid_to IS NULL)$$ ),
  (10, 'core.product_prices', 'validity', 'critical',
   'Selling price exceeds MRP or price <= 0',
   $$SELECT count(*) FROM core.product_prices WHERE selling_price > mrp OR selling_price <= 0 OR mrp <= 0$$),
  (11, 'core.suppliers', 'uniqueness', 'critical',
   'Supplier does not have exactly one current supplier_history row',
   $$SELECT count(*) FROM core.suppliers s WHERE (SELECT count(*) FROM core.supplier_history h WHERE h.supplier_id = s.supplier_id AND h.valid_to IS NULL) <> 1$$),
  (12, 'core.order_items', 'consistency', 'warning',
   'Order item unit_price disagrees with product_prices active at order placed_at',
   $$SELECT count(*) FROM core.order_items oi
     JOIN core.orders o ON o.order_id = oi.order_id
     LEFT JOIN core.product_prices pp
       ON pp.product_id = oi.product_id
      AND pp.valid_from <= o.placed_at
      AND (pp.valid_to IS NULL OR pp.valid_to > o.placed_at)
     WHERE pp.price_id IS NOT NULL AND oi.unit_price <> pp.selling_price$$ ),
  (13, 'core.batches', 'integrity', 'warning',
   'Batch has no GRN receipt or ledger movement trace',
   $$SELECT count(*) FROM core.batches b WHERE NOT EXISTS (SELECT 1 FROM core.grn_items gi WHERE gi.batch_id = b.batch_id) AND NOT EXISTS (SELECT 1 FROM core.stock_movements sm WHERE sm.batch_id = b.batch_id)$$ ),
  (14, 'core.orders', 'timeliness', 'warning',
   'Delivered timestamp precedes placed_at or unfulfilled PLACED order older than 24h vs dataset max',
   $$SELECT count(*) FROM core.orders WHERE (delivered_at IS NOT NULL AND delivered_at < placed_at) OR (status = 'PLACED' AND placed_at < DATE '2026-12-30')$$ ),
  (15, 'core.stock_movements', 'timeliness', 'warning',
   'Stock movements routed to default catch-all partition outside 2026 bounds',
   $$SELECT count(*) FROM core.stock_movements_default$$ )
ON CONFLICT (rule_id) DO UPDATE
  SET table_name       = EXCLUDED.table_name,
      dimension        = EXCLUDED.dimension,
      severity         = EXCLUDED.severity,
      description      = EXCLUDED.description,
      failing_rows_sql = EXCLUDED.failing_rows_sql;
