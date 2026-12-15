BEGIN;
SELECT plan(10);
SELECT tests.load_fixture();

-- 1-3: safe numeric casting
SELECT is(staging.try_numeric(U&'\20B91,299.00'), 1299.00::numeric, 'try_numeric parses INR symbol and commas');
SELECT is(staging.try_numeric('Rs. 50.50'), 50.50::numeric, 'try_numeric parses Rs. prefix');
SELECT is(staging.try_numeric('N/A'), NULL::numeric, 'try_numeric returns NULL on non-numeric text');

-- 4-6: safe date casting
SELECT is(staging.try_date('2026-03-15'), DATE '2026-03-15', 'try_date parses ISO date');
SELECT is(staging.try_date('15/03/2026'), DATE '2026-03-15', 'try_date parses DD/MM/YYYY date');
SELECT is(staging.try_date('31/02/2026'), NULL::date, 'try_date rejects calendar-invalid 31/02/2026');

-- 7-9: staging.process_products clean, dedupe, reject, upsert & reconciliation
WITH r AS (
  INSERT INTO audit.etl_run_log (pipeline, source_file, status)
  VALUES ('products', 'pgtap_test.csv', 'RUNNING')
  RETURNING run_id
)
INSERT INTO staging.products_raw (run_id, sku, name, brand, category_path, mrp, selling_price, reorder_level)
SELECT run_id, v.sku, v.name, v.brand, v.cat, v.mrp, v.sp, v.rl
FROM r
CROSS JOIN (VALUES
  ('test-etl-01', '  earlier dup  ', 'TEST Brand', 'TEST Root > TEST Snacks', '100', '90', '15'),
  ('test-etl-01', '  amul  test   snack ', 'TEST Brand', 'TEST Root > TEST Snacks', U&'\20B9120.00', U&'\20B9100.00', '25'),
  ('test-etl-02', 'Over MRP Item', 'TEST Brand', 'TEST Root > TEST Snacks', '50', '60', '10'),
  ('test-etl-03', 'Non Leaf Item', 'TEST Brand', 'TEST Root', '50', '40', '10')
) AS v(sku, name, brand, cat, mrp, sp, rl);

DO $$
DECLARE
  v_run_id BIGINT;
BEGIN
  SELECT max(run_id) INTO v_run_id
  FROM audit.etl_run_log
  WHERE source_file = 'pgtap_test.csv';
  CALL staging.process_products(v_run_id, 4);
END $$;

SELECT is(
  (SELECT rows_inserted::int FROM audit.etl_run_log WHERE source_file = 'pgtap_test.csv' ORDER BY run_id DESC LIMIT 1),
  1,
  'process_products inserted exactly 1 deduplicated valid SKU'
);

SELECT is(
  (SELECT rows_rejected::int FROM audit.etl_run_log WHERE source_file = 'pgtap_test.csv' ORDER BY run_id DESC LIMIT 1),
  3,
  'rule 1 & rule 2: process_products rejected superseded dup + price>mrp + non-leaf category (3 rows)'
);

SELECT is(
  (SELECT name::text FROM core.products WHERE sku = 'TEST-ETL-01'),
  'Amul Test Snack',
  'staging clean normalized product title whitespace and casing'
);

-- 10: Data quality check detects injected invalid customer email
INSERT INTO core.customers (full_name, phone, email, city)
VALUES ('Bad Email DQ', '+919000000001', 'not-a-valid-email', 'Mumbai');

SELECT audit.run_dq_checks();

SELECT ok(
  (SELECT failing_rows > 0 FROM audit.v_dq_latest WHERE rule_id = 1),
  'audit.run_dq_checks detected injected invalid email in rule 1'
);

SELECT * FROM finish();
ROLLBACK;
