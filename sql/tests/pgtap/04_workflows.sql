BEGIN;
SELECT plan(24);
SELECT tests.load_fixture();

-- 1-4: FEFO place_order spanning 2 batches (5 from b_soon + 2 from b_late)
SELECT lives_ok(
  format($$SELECT core.place_order(%s, %s, '[{"product_id": %s, "qty": 7}]'::jsonb, %s)$$,
         tests.fx('cust'), tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('addr')),
  'FEFO order spanning two batches succeeds'
);

SELECT set_eq(
  format($$SELECT batch_id::int, quantity::int FROM core.order_items
           WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = %s)$$,
         tests.fx('cust')),
  format($$VALUES (%s, 5), (%s, 2)$$, tests.fx('b_soon')::int, tests.fx('b_late')::int),
  'rule 8: FEFO takes all 5 units from earlier-expiring batch first, then 2 from later'
);

SELECT is(
  (SELECT total_amount::numeric FROM core.orders
   WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = tests.fx('cust'))),
  (7 * 28.00)::numeric,
  'order total_amount equals SUM(quantity * unit_price)'
);

SELECT is(
  core.fn_stock_on_hand(tests.fx('wh_a')::int, tests.fx('p_milk')::int)::int,
  8,
  'remaining TEST-MILK stock is 15 - 7 = 8'
);

-- 5-6: Atomicity on insufficient stock
SELECT throws_ok(
  format($$SELECT core.place_order(%s, %s, '[{"product_id": %s, "qty": 999}]'::jsonb, %s)$$,
         tests.fx('cust'), tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('addr')),
  '23514', NULL, 'rule 13: insufficient stock order raises 23514'
);

SELECT is_empty(
  format($$SELECT 1 FROM core.orders WHERE customer_id = %s AND total_amount > 500$$, tests.fx('cust')),
  'atomicity: failed order left no header row behind'
);

-- 7-8: try_place_order logs stock-out and returns NULL
SELECT is(
  core.try_place_order(
    tests.fx('cust')::int,
    tests.fx('wh_a')::int,
    format('[{"product_id": %s, "qty": 999}]', tests.fx('p_milk'))::jsonb,
    tests.fx('addr')::int
  ),
  NULL::bigint,
  'try_place_order returns NULL on stock-out'
);

SELECT isnt_empty(
  format($$SELECT 1 FROM audit.order_failures WHERE customer_id = %s$$, tests.fx('cust')),
  'try_place_order logged stock-out failure to audit.order_failures'
);

-- 9-10: Rule 9 near-expiry batch (<= CURRENT_DATE + 2) is unsellable
INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
VALUES (tests.fx('p_milk'), 'TEST-NEAR-EXP', CURRENT_DATE - 3, CURRENT_DATE + 1, 20.00);

INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
VALUES (
  tests.fx('wh_a'), tests.fx('p_milk'),
  (SELECT batch_id FROM core.batches WHERE product_id = tests.fx('p_milk') AND batch_code = 'TEST-NEAR-EXP'),
  'PURCHASE_RECEIPT', 50, 'TEST', now()
);

SELECT throws_ok(
  format($$SELECT core.place_order(%s, %s, '[{"product_id": %s, "qty": 10}]'::jsonb, %s)$$,
         tests.fx('cust'), tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('addr')),
  '23514', NULL, 'rule 9: near-expiry batch (50 units) is excluded so requesting 10 fails'
);

SELECT is(
  (SELECT quantity FROM core.stock_levels
   WHERE warehouse_id = tests.fx('wh_a')
     AND batch_id = (SELECT batch_id FROM core.batches WHERE product_id = tests.fx('p_milk') AND batch_code = 'TEST-NEAR-EXP')),
  50,
  'near-expiry batch remained untouched by failed order'
);

-- 11-12: write_off_expired with large p_chunk writes off near-expiry batch without COMMIT inside test tx
SELECT lives_ok(
  $$CALL core.write_off_expired(1000000)$$,
  'write_off_expired runs safely inside transaction when chunk > rows'
);

SELECT is(
  (SELECT quantity FROM core.stock_levels
   WHERE warehouse_id = tests.fx('wh_a')
     AND batch_id = (SELECT batch_id FROM core.batches WHERE product_id = tests.fx('p_milk') AND batch_code = 'TEST-NEAR-EXP')),
  0,
  'rule 9: write_off_expired zeroed out near-expiry batch via WASTAGE'
);

-- 13-14: Reorder alert view & WITH CHECK OPTION on v_active_stores
SELECT isnt_empty(
  format($$SELECT 1 FROM core.v_reorder_alerts WHERE warehouse_id = %s AND product_id = %s$$,
         tests.fx('wh_a'), tests.fx('p_milk')),
  'rule 15: v_reorder_alerts surfaces TEST-MILK after stock dropped to 8 (< reorder_level 10)'
);

SELECT throws_ok(
  $$INSERT INTO core.v_active_stores (warehouse_code, name, warehouse_type, city, locality, is_active)
    VALUES ('TEST-INACT', 'Inactive Store', 'DARK_STORE', 'Mumbai', 'Powai', FALSE)$$,
  '44000', NULL, 'v_active_stores WITH CHECK OPTION rejects inactive store insert'
);

-- 15-18: Purchase Order creation & receive_goods 5% tolerance
SELECT lives_ok(
  format($$SELECT core.create_purchase_order(%s, %s, '[{"product_id": %s, "qty": 100, "unit_cost": 20.00}]'::jsonb, %s)$$,
         tests.fx('sup'), tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('emp_a')),
  'create_purchase_order creates DRAFT PO'
);

UPDATE core.purchase_orders
SET status = 'APPROVED'
WHERE po_id = (SELECT max(po_id) FROM core.purchase_orders WHERE supplier_id = tests.fx('sup'));

SELECT throws_ok(
  format($$SELECT core.receive_goods(
             (SELECT max(po_id) FROM core.purchase_orders WHERE supplier_id = %s),
             '[{"product_id": %s, "qty": 106}]'::jsonb,
             %s)$$,
         tests.fx('sup'), tests.fx('p_milk'), tests.fx('emp_a')),
  '23514', NULL, 'rule 11: receive_goods rejects > 5% over-receipt (106 on 100)'
);

SELECT lives_ok(
  format($$SELECT core.receive_goods(
             (SELECT max(po_id) FROM core.purchase_orders WHERE supplier_id = %s),
             '[{"product_id": %s, "qty": 105}]'::jsonb,
             %s)$$,
         tests.fx('sup'), tests.fx('p_milk'), tests.fx('emp_a')),
  'control: receive_goods accepts exactly 5% over-receipt (105 on 100)'
);

SELECT is(
  (SELECT status FROM core.purchase_orders
   WHERE po_id = (SELECT max(po_id) FROM core.purchase_orders WHERE supplier_id = tests.fx('sup'))),
  'RECEIVED',
  'receive_goods transitions PO to RECEIVED once ordered_qty is met'
);

-- 19-24: process_return (Rule 14)
-- Deliver the earlier milk order (non-returnable category)
UPDATE core.orders SET status = 'PACKED'
WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = tests.fx('cust'));
UPDATE core.orders SET status = 'OUT_FOR_DELIVERY'
WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = tests.fx('cust'));
UPDATE core.orders SET status = 'DELIVERED', delivered_at = now()
WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = tests.fx('cust'));

SELECT throws_ok(
  format($$SELECT core.process_return(
             (SELECT min(order_item_id) FROM core.order_items
              WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = %s)),
             1, 'Spoiled')$$,
         tests.fx('cust')),
  'P0001', NULL, 'rule 14: return rejected for non-returnable category (TEST Dairy)'
);

-- Place & deliver returnable order (TEST-CHIPS)
SELECT lives_ok(
  format($$SELECT core.place_order(%s, %s, '[{"product_id": %s, "qty": 4}]'::jsonb, %s)$$,
         tests.fx('cust'), tests.fx('wh_a'), tests.fx('p_chips'), tests.fx('addr')),
  'place_order for returnable TEST-CHIPS succeeds'
);

UPDATE core.orders SET status = 'PACKED'
WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = tests.fx('cust'));
UPDATE core.orders SET status = 'OUT_FOR_DELIVERY'
WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = tests.fx('cust'));
UPDATE core.orders SET status = 'DELIVERED', delivered_at = now()
WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = tests.fx('cust'));

SELECT lives_ok(
  format($$SELECT core.process_return(
             (SELECT max(order_item_id) FROM core.order_items
              WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = %s)),
             2, 'Damaged pack')$$,
         tests.fx('cust')),
  'control: valid return of 2 TEST-CHIPS inside return window succeeds'
);

SELECT is(
  core.fn_stock_on_hand(tests.fx('wh_a')::int, tests.fx('p_chips')::int)::int,
  18,
  'return restored 2 units of TEST-CHIPS back to stock_levels (20 - 4 + 2 = 18)'
);

SELECT throws_ok(
  format($$SELECT core.process_return(
             (SELECT max(order_item_id) FROM core.order_items
              WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = %s)),
             3, 'Too many')$$,
         tests.fx('cust')),
  'P0001', NULL, 'returning more units than purchased (2 + 3 > 4) is rejected'
);

UPDATE core.orders
SET placed_at = now() - interval '35 days',
    delivered_at = now() - interval '30 days'
WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = tests.fx('cust'));

SELECT throws_ok(
  format($$SELECT core.process_return(
             (SELECT max(order_item_id) FROM core.order_items
              WHERE order_id = (SELECT max(order_id) FROM core.orders WHERE customer_id = %s)),
             1, 'Too late')$$,
         tests.fx('cust')),
  'P0001', NULL, 'rule 14: return rejected once 7-day window has expired'
);

SELECT * FROM finish();
ROLLBACK;
