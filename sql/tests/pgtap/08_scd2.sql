BEGIN;
SELECT plan(10);
SELECT tests.load_fixture();

-- 1-7: SCD Type 2 product_prices
SELECT is(
  (SELECT count(*)::int FROM core.product_prices WHERE product_id = tests.fx('p_milk') AND valid_to IS NULL),
  1,
  'fixture product starts with 1 current price version'
);

SELECT is(
  core.set_product_price(tests.fx('p_milk')::int, 30.00, 28.00),
  FALSE,
  'set_product_price is idempotent when mrp and selling_price are unchanged'
);

SELECT is(
  core.set_product_price(tests.fx('p_milk')::int, 35.00, 32.00, clock_timestamp() + interval '1 second'),
  TRUE,
  'rule 17: set_product_price creates a new version when price changes'
);

SELECT is(
  (SELECT count(*)::int FROM core.product_prices WHERE product_id = tests.fx('p_milk')),
  2,
  'rule 17: price history retains 2 versions'
);

SELECT is(
  (SELECT selling_price::numeric FROM core.product_prices
   WHERE product_id = tests.fx('p_milk')
   ORDER BY valid_from ASC LIMIT 1),
  28.00::numeric,
  'old price version (28.00) remains intact for point-in-time queries'
);

SELECT throws_ok(
  format($$INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
           VALUES (%s, 25.00, 30.00, now() - interval '1 hour', NULL, FALSE)$$,
         tests.fx('p_milk')),
  '23P01', NULL, 'GiST exclusion constraint rejects overlapping price validity range'
);

SELECT throws_ok(
  format($$SELECT core.set_product_price(%s, 40.00, 38.00, now() - interval '1 day')$$,
         tests.fx('p_milk')),
  'P0001', NULL, 'backdating effective timestamp before current version throws'
);

-- 8-10: SCD Type 2 core.supplier_history trigger
SELECT is(
  (SELECT count(*)::int FROM core.supplier_history WHERE supplier_id = tests.fx('sup')),
  1,
  'supplier insert auto-backfilled 1 version in core.supplier_history'
);

UPDATE core.suppliers
SET updated_at = now() + interval '5 minutes'
WHERE supplier_id = tests.fx('sup');

SELECT is(
  (SELECT count(*)::int FROM core.supplier_history WHERE supplier_id = tests.fx('sup')),
  1,
  'updating only updated_at does not emit a duplicate supplier_history version'
);

UPDATE core.suppliers
SET payment_terms_days = 45
WHERE supplier_id = tests.fx('sup');

SELECT is(
  (SELECT count(*)::int FROM core.supplier_history WHERE supplier_id = tests.fx('sup')),
  2,
  'changing payment_terms_days emits a new supplier_history version'
);

SELECT * FROM finish();
ROLLBACK;
