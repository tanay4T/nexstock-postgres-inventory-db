BEGIN;
SELECT plan(15);
SELECT tests.load_fixture();

-- 1. Stock sync via AFTER INSERT trigger on ledger
SELECT is(
  core.fn_stock_on_hand(tests.fx('wh_a')::int, tests.fx('p_milk')::int)::int,
  15,
  'fixture receipts synchronized stock_levels to 15 via trigger'
);

-- 2. BEFORE INSERT block_negative_stock guard + error message
SELECT throws_ok(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES (%s, %s, %s, 'SALE', -6, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  '23514', NULL, 'rule 5: overselling batch b_soon (5 units) is blocked'
);

SELECT throws_like(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES (%s, %s, %s, 'SALE', -6, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  'Insufficient stock%',
  'negative-stock trigger emits descriptive Insufficient stock error'
);

-- 3. Mixed movements stay reconciled with stock_levels
SELECT lives_ok(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES
             (%s, %s, %s, 'PURCHASE_RECEIPT', 4, 'TEST', now()),
             (%s, %s, %s, 'SALE', -3, 'TEST', now()),
             (%s, %s, %s, 'ADJUSTMENT', -1, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon'),
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon'),
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  'control: valid receipt + sale + negative adjustment succeed'
);

SELECT is(
  core.fn_stock_on_hand(tests.fx('wh_a')::int, tests.fx('p_milk')::int)::int,
  15,
  'stock_levels reflects net 0 change (+4 -3 -1 = 0) accurately'
);

SELECT is(
  (SELECT quantity FROM core.stock_levels
   WHERE warehouse_id = tests.fx('wh_a') AND product_id = tests.fx('p_milk') AND batch_id = tests.fx('b_soon')),
  (SELECT sum(quantity)::int FROM core.stock_movements
   WHERE warehouse_id = tests.fx('wh_a') AND product_id = tests.fx('p_milk') AND batch_id = tests.fx('b_soon')),
  'rule 6: stock_levels equals SUM(stock_movements.quantity) for batch'
);

-- Zero out batch completely is allowed
SELECT lives_ok(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES (%s, %s, %s, 'SALE', -5, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  'control: draining a batch to exactly 0 succeeds'
);

SELECT is(
  (SELECT quantity FROM core.stock_levels
   WHERE warehouse_id = tests.fx('wh_a') AND product_id = tests.fx('p_milk') AND batch_id = tests.fx('b_soon')),
  0,
  'batch balance reaches 0 without error'
);

-- 4. updated_at trigger & audit.change_log trigger on core.products
SELECT ok(
  (SELECT count(*) = 1 FROM audit.change_log
   WHERE table_name = 'core.products'
     AND operation = 'INSERT'
     AND (new_data->>'product_id')::int = tests.fx('p_milk')),
  'audit trigger logged INSERT for TEST-MILK'
);

SELECT lives_ok(
  format($$UPDATE core.products SET updated_at = '2020-01-01+00', name = 'Test Milk 500ml Updated'
           WHERE product_id = %s$$,
         tests.fx('p_milk')),
  'product update succeeds'
);

SELECT ok(
  (SELECT updated_at > '2025-01-01+00' FROM core.products WHERE product_id = tests.fx('p_milk')),
  'set_updated_at trigger overwrote stale updated_at with now()'
);

SELECT ok(
  (SELECT count(*) = 1 FROM audit.change_log
   WHERE table_name = 'core.products'
     AND operation = 'UPDATE'
     AND (new_data->>'product_id')::int = tests.fx('p_milk')
     AND old_data->>'name' = 'Test Milk 500ml'
     AND new_data->>'name' = 'Test Milk 500ml Updated'),
  'audit trigger captured old_data and new_data JSON on UPDATE'
);

-- Verify triggers actually exist on expected tables
SELECT has_trigger('core', 'stock_movements', 'trg_stock_movements_block_neg', 'block_neg trigger attached');
SELECT has_trigger('core', 'stock_movements', 'trg_stock_movements_sync_levels', 'sync_levels trigger attached');
SELECT has_trigger('core', 'products', 'trg_audit_products', 'audit trigger attached to products');

SELECT * FROM finish();
ROLLBACK;
