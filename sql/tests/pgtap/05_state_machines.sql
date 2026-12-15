BEGIN;
SELECT plan(16);
SELECT tests.load_fixture();

INSERT INTO core.purchase_orders (po_number, supplier_id, warehouse_id, created_by, status, expected_delivery_date)
VALUES
  ('TEST-SM-PO-1', tests.fx('sup'), tests.fx('wh_a'), tests.fx('emp_a'), 'DRAFT', CURRENT_DATE + 2),
  ('TEST-SM-PO-2', tests.fx('sup'), tests.fx('wh_a'), tests.fx('emp_a'), 'DRAFT', CURRENT_DATE + 2),
  ('TEST-SM-PO-3', tests.fx('sup'), tests.fx('wh_a'), tests.fx('emp_a'), 'DRAFT', CURRENT_DATE + 2);

INSERT INTO core.orders (order_number, customer_id, address_id, warehouse_id, status, total_amount)
VALUES
  ('TEST-SM-ORD-1', tests.fx('cust'), tests.fx('addr'), tests.fx('wh_a'), 'PLACED', 28.00),
  ('TEST-SM-ORD-2', tests.fx('cust'), tests.fx('addr'), tests.fx('wh_a'), 'PLACED', 28.00);

-- Valid PO state transitions (Rule 10)
SELECT lives_ok($$UPDATE core.purchase_orders SET status = 'APPROVED' WHERE po_number = 'TEST-SM-PO-1'$$,
                'rule 10: PO DRAFT -> APPROVED allowed');
SELECT lives_ok($$UPDATE core.purchase_orders SET status = 'PARTIALLY_RECEIVED' WHERE po_number = 'TEST-SM-PO-1'$$,
                'rule 10: PO APPROVED -> PARTIALLY_RECEIVED allowed');
SELECT lives_ok($$UPDATE core.purchase_orders SET status = 'RECEIVED' WHERE po_number = 'TEST-SM-PO-1'$$,
                'rule 10: PO PARTIALLY_RECEIVED -> RECEIVED allowed');
SELECT lives_ok($$UPDATE core.purchase_orders SET status = 'CANCELLED' WHERE po_number = 'TEST-SM-PO-2'$$,
                'rule 10: PO DRAFT -> CANCELLED allowed');
SELECT lives_ok($$UPDATE core.purchase_orders SET status = 'APPROVED' WHERE po_number = 'TEST-SM-PO-3'$$,
                'PO APPROVED step for cancel check');
SELECT lives_ok($$UPDATE core.purchase_orders SET status = 'CANCELLED' WHERE po_number = 'TEST-SM-PO-3'$$,
                'rule 10: PO APPROVED -> CANCELLED allowed');

-- Forbidden PO state transitions
SELECT throws_ok($$UPDATE core.purchase_orders SET status = 'DRAFT' WHERE po_number = 'TEST-SM-PO-1'$$,
                 '23514', NULL, 'rule 10: PO RECEIVED -> DRAFT rejected');
SELECT throws_ok($$UPDATE core.purchase_orders SET status = 'APPROVED' WHERE po_number = 'TEST-SM-PO-2'$$,
                 '23514', NULL, 'rule 10: PO CANCELLED -> APPROVED rejected');
INSERT INTO core.purchase_orders (po_number, supplier_id, warehouse_id, created_by, status, expected_delivery_date)
VALUES ('TEST-SM-PO-4', tests.fx('sup'), tests.fx('wh_a'), tests.fx('emp_a'), 'DRAFT', CURRENT_DATE + 2);

SELECT throws_ok($$UPDATE core.purchase_orders SET status = 'RECEIVED' WHERE po_number = 'TEST-SM-PO-4'$$,
                 '23514', NULL, 'rule 10: PO DRAFT -> RECEIVED (skipping APPROVED) rejected');

-- Valid Order state transitions (Rule 12)
SELECT lives_ok($$UPDATE core.orders SET status = 'PACKED' WHERE order_number = 'TEST-SM-ORD-1'$$,
                'rule 12: Order PLACED -> PACKED allowed');
SELECT lives_ok($$UPDATE core.orders SET status = 'OUT_FOR_DELIVERY' WHERE order_number = 'TEST-SM-ORD-1'$$,
                'rule 12: Order PACKED -> OUT_FOR_DELIVERY allowed');
SELECT lives_ok($$UPDATE core.orders SET status = 'DELIVERED', delivered_at = now() WHERE order_number = 'TEST-SM-ORD-1'$$,
                'rule 12: Order OUT_FOR_DELIVERY -> DELIVERED allowed');
SELECT lives_ok($$UPDATE core.orders SET status = 'CANCELLED' WHERE order_number = 'TEST-SM-ORD-2'$$,
                'rule 12: Order PLACED -> CANCELLED allowed');

-- Forbidden Order state transitions
SELECT throws_ok($$UPDATE core.orders SET status = 'CANCELLED' WHERE order_number = 'TEST-SM-ORD-1'$$,
                 '23514', NULL, 'rule 12: Order DELIVERED -> CANCELLED rejected');
SELECT throws_ok($$UPDATE core.orders SET status = 'PLACED' WHERE order_number = 'TEST-SM-ORD-2'$$,
                 '23514', NULL, 'rule 12: Order CANCELLED -> PLACED rejected');
INSERT INTO core.orders (order_number, customer_id, address_id, warehouse_id, status, total_amount)
VALUES ('TEST-SM-ORD-3', tests.fx('cust'), tests.fx('addr'), tests.fx('wh_a'), 'PLACED', 28.00);

SELECT throws_ok($$UPDATE core.orders SET status = 'DELIVERED' WHERE order_number = 'TEST-SM-ORD-3'$$,
                 '23514', NULL, 'rule 12: Order PLACED -> DELIVERED (skipping PACKED/OFD) rejected');

SELECT * FROM finish();
ROLLBACK;
