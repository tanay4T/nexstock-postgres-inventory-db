-- 01_fixture.sql
-- Deterministic minimal fixture world loaded inside test transactions (or test clones).

CREATE OR REPLACE FUNCTION tests.load_fixture()
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
  v_cat_root INT;
  v_cat_nr   INT;
  v_cat_ret  INT;
  v_brand    INT;
  v_sup      INT;
  v_wa       INT;
  v_wb       INT;
  v_emp_a    INT;
  v_emp_b    INT;
  v_milk     INT;
  v_chips    INT;
  v_b1       INT;
  v_b2       INT;
  v_b_chips  INT;
  v_cust     INT;
  v_addr     INT;
BEGIN
  DELETE FROM tests.fixture_ids;

  INSERT INTO core.categories (name, parent_category_id, is_leaf, is_returnable, return_window_days)
  VALUES ('TEST Root', NULL, FALSE, FALSE, 0)
  RETURNING category_id INTO v_cat_root;

  INSERT INTO core.categories (name, parent_category_id, is_leaf, is_returnable, return_window_days)
  VALUES ('TEST Dairy', v_cat_root, TRUE, FALSE, 0)
  RETURNING category_id INTO v_cat_nr;

  INSERT INTO core.categories (name, parent_category_id, is_leaf, is_returnable, return_window_days)
  VALUES ('TEST Snacks', v_cat_root, TRUE, TRUE, 7)
  RETURNING category_id INTO v_cat_ret;

  INSERT INTO core.brands (name)
  VALUES ('TEST Brand')
  RETURNING brand_id INTO v_brand;

  INSERT INTO core.suppliers (supplier_code, name, gstin, lead_time_days, city, payment_terms_days)
  VALUES ('TEST-SUP-01', 'TEST Supplier Co', '27TESTSUP123R1Z', 2, 'Mumbai', 15)
  RETURNING supplier_id INTO v_sup;

  INSERT INTO core.warehouses (warehouse_code, name, warehouse_type, city, locality)
  VALUES ('TEST-DS-A', 'TEST Store A', 'DARK_STORE', 'Mumbai', 'Bandra')
  RETURNING warehouse_id INTO v_wa;

  INSERT INTO core.warehouses (warehouse_code, name, warehouse_type, city, locality)
  VALUES ('TEST-DS-B', 'TEST Store B', 'DARK_STORE', 'Delhi', 'Saket')
  RETURNING warehouse_id INTO v_wb;

  INSERT INTO core.employees (warehouse_id, full_name, role)
  VALUES (v_wa, 'TEST Picker A', 'PICKER')
  RETURNING employee_id INTO v_emp_a;

  INSERT INTO core.employees (warehouse_id, full_name, role)
  VALUES (v_wb, 'TEST Picker B', 'PICKER')
  RETURNING employee_id INTO v_emp_b;

  INSERT INTO core.products (sku, name, brand_id, category_id, unit_of_measure, reorder_level)
  VALUES ('TEST-MILK', 'Test Milk 500ml', v_brand, v_cat_nr, '500ml', 10)
  RETURNING product_id INTO v_milk;
  PERFORM core.set_product_price(v_milk, 30.00, 28.00);

  INSERT INTO core.products (sku, name, brand_id, category_id, unit_of_measure, reorder_level)
  VALUES ('TEST-CHIPS', 'Test Masala Chips 100g', v_brand, v_cat_ret, '100g', 10)
  RETURNING product_id INTO v_chips;
  PERFORM core.set_product_price(v_chips, 50.00, 45.00);

  -- Two sellable batches of Test Milk: b1 expires sooner (FEFO picks it first)
  INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
  VALUES (v_milk, 'TEST-B-SOON', CURRENT_DATE - 2, CURRENT_DATE + 10, 20.00)
  RETURNING batch_id INTO v_b1;

  INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
  VALUES (v_milk, 'TEST-B-LATE', CURRENT_DATE - 1, CURRENT_DATE + 30, 20.00)
  RETURNING batch_id INTO v_b2;

  INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
  VALUES (v_chips, 'TEST-B-CHIPS', CURRENT_DATE - 5, CURRENT_DATE + 90, 30.00)
  RETURNING batch_id INTO v_b_chips;

  -- Stock arrives exclusively through ledger movements so triggers populate stock_levels
  INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
  VALUES
    (v_wa, v_milk,  v_b1,      'PURCHASE_RECEIPT',  5, 'TEST', now()),
    (v_wa, v_milk,  v_b2,      'PURCHASE_RECEIPT', 10, 'TEST', now()),
    (v_wa, v_chips, v_b_chips, 'PURCHASE_RECEIPT', 20, 'TEST', now()),
    (v_wb, v_chips, v_b_chips, 'PURCHASE_RECEIPT',  3, 'TEST', now());

  INSERT INTO core.customers (full_name, phone, email, city)
  VALUES ('Test Customer', '+919999999999', 'test.fixture@example.com', 'Mumbai')
  RETURNING customer_id INTO v_cust;

  INSERT INTO core.addresses (customer_id, nearest_warehouse_id, label, street_line, locality, pincode, is_default)
  VALUES (v_cust, v_wa, 'HOME', '101 Test Lane', 'Bandra', '400050', TRUE)
  RETURNING address_id INTO v_addr;

  INSERT INTO core.user_warehouse_access (db_user, warehouse_id)
  VALUES ('clerk_mumbai', v_wa), ('clerk_delhi', v_wb)
  ON CONFLICT DO NOTHING;

  INSERT INTO tests.fixture_ids (k, v) VALUES
    ('cat_root', v_cat_root),
    ('cat_nr',   v_cat_nr),
    ('cat_ret',  v_cat_ret),
    ('brand',    v_brand),
    ('sup',      v_sup),
    ('wh_a',     v_wa),
    ('wh_b',     v_wb),
    ('emp_a',    v_emp_a),
    ('emp_b',    v_emp_b),
    ('p_milk',   v_milk),
    ('p_chips',  v_chips),
    ('b_soon',   v_b1),
    ('b_late',   v_b2),
    ('b_chips',  v_b_chips),
    ('cust',     v_cust),
    ('addr',     v_addr);
END;
$$;

GRANT EXECUTE ON FUNCTION tests.load_fixture() TO PUBLIC;
