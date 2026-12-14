-- 002_rls_and_masking.sql
-- Day 24: Row-Level Security by warehouse, SECURITY DEFINER workflow guards,
-- security_invoker views, and PII-masked analytics view.

CREATE TABLE IF NOT EXISTS core.user_warehouse_access (
  db_user      NAME NOT NULL,
  warehouse_id INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  PRIMARY KEY (db_user, warehouse_id)
);

INSERT INTO core.user_warehouse_access (db_user, warehouse_id)
VALUES ('clerk_mumbai', 2), ('clerk_delhi', 3)
ON CONFLICT DO NOTHING;

-- Helper uses session_user (NOT current_user) so it sees caller identity inside SECURITY DEFINER
CREATE OR REPLACE FUNCTION core.visible_warehouses()
RETURNS INT[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = core, pg_temp
AS $$
  SELECT CASE
    WHEN pg_has_role(session_user, 'nx_admin', 'member')
      OR pg_has_role(session_user, 'nx_analyst', 'member')
    THEN (SELECT array_agg(warehouse_id) FROM core.warehouses)
    ELSE (
      SELECT COALESCE(array_agg(warehouse_id), '{}'::int[])
      FROM core.user_warehouse_access
      WHERE db_user = session_user
    )
  END;
$$;

REVOKE ALL ON FUNCTION core.visible_warehouses() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.visible_warehouses() TO nx_admin, nx_analyst, nx_warehouse_clerk;

-- Enable RLS on store-scoped tables
DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['stock_levels', 'stock_movements', 'orders', 'wastage_records'] LOOP
    EXECUTE format('ALTER TABLE core.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('DROP POLICY IF EXISTS wh_read ON core.%I', t);
    EXECUTE format(
      'CREATE POLICY wh_read ON core.%I FOR SELECT USING (warehouse_id = ANY (core.visible_warehouses()))',
      t
    );
    EXECUTE format('DROP POLICY IF EXISTS admin_write ON core.%I', t);
    EXECUTE format(
      'CREATE POLICY admin_write ON core.%I FOR ALL TO nx_admin USING (true) WITH CHECK (true)',
      t
    );
  END LOOP;
END $$;

ALTER TABLE core.order_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS via_order ON core.order_items;
CREATE POLICY via_order ON core.order_items FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM core.orders o WHERE o.order_id = order_items.order_id
    )
  );
DROP POLICY IF EXISTS admin_write ON core.order_items;
CREATE POLICY admin_write ON core.order_items FOR ALL TO nx_admin
  USING (true) WITH CHECK (true);

-- Retrofit workflow functions as SECURITY DEFINER with warehouse access guard + locked search_path
CREATE OR REPLACE FUNCTION core.place_order(
  p_customer_id INT,
  p_warehouse_id INT,
  p_items JSONB,
  p_address_id INT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = core, pg_temp
AS $$
DECLARE
  v_order_id   BIGINT;
  v_order_no   VARCHAR(40);
  v_address_id INT;
  v_item       RECORD;
  v_batch      RECORD;
  v_needed     INT;
  v_take       INT;
  v_price      NUMERIC(12,2);
  v_mrp        NUMERIC(12,2);
BEGIN
  IF NOT (p_warehouse_id = ANY (core.visible_warehouses())) THEN
    RAISE EXCEPTION 'No access to warehouse %', p_warehouse_id USING ERRCODE = '42501';
  END IF;

  IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Order must contain at least one item' USING ERRCODE = '22023';
  END IF;

  v_address_id := p_address_id;
  IF v_address_id IS NULL THEN
    SELECT address_id INTO v_address_id
    FROM core.addresses
    WHERE customer_id = p_customer_id
    ORDER BY is_default DESC, address_id ASC
    LIMIT 1;
  END IF;

  IF v_address_id IS NULL THEN
    RAISE EXCEPTION 'No delivery address found for customer %', p_customer_id USING ERRCODE = '23503';
  END IF;

  v_order_no := 'ORD-LIVE-' || nextval('core.order_number_seq');

  INSERT INTO core.orders (
    order_number, customer_id, address_id, warehouse_id, status, total_amount, placed_at
  )
  VALUES (
    v_order_no, p_customer_id, v_address_id, p_warehouse_id, 'PLACED', 0.00, now()
  )
  RETURNING order_id INTO v_order_id;

  FOR v_item IN
    SELECT
      (e->>'product_id')::INT AS product_id,
      SUM((e->>'qty')::INT)::INT AS qty
    FROM jsonb_array_elements(p_items) e
    GROUP BY (e->>'product_id')::INT
    ORDER BY 1
  LOOP
    IF v_item.qty <= 0 THEN
      RAISE EXCEPTION 'Item quantity must be positive for product %', v_item.product_id USING ERRCODE = '22023';
    END IF;

    v_needed := v_item.qty;

    SELECT pp.selling_price, pp.mrp
    INTO v_price, v_mrp
    FROM core.product_prices pp
    WHERE pp.product_id = v_item.product_id
      AND pp.valid_to IS NULL
    LIMIT 1;

    IF v_price IS NULL THEN
      RAISE EXCEPTION 'No active price in core.product_prices for product %', v_item.product_id
        USING ERRCODE = '23503';
    END IF;

    FOR v_batch IN
      SELECT sl.batch_id, (sl.quantity - sl.reserved_quantity) AS avail_qty
      FROM core.stock_levels sl
      INNER JOIN core.batches b ON b.batch_id = sl.batch_id
      WHERE sl.warehouse_id = p_warehouse_id
        AND sl.product_id   = v_item.product_id
        AND (sl.quantity - sl.reserved_quantity) > 0
        AND b.expiry_date > CURRENT_DATE + 2
      ORDER BY b.expiry_date ASC, sl.batch_id ASC
      FOR UPDATE OF sl
    LOOP
      EXIT WHEN v_needed = 0;
      v_take := LEAST(v_needed, v_batch.avail_qty);

      INSERT INTO core.order_items (order_id, product_id, batch_id, quantity, unit_price, unit_mrp)
      VALUES (v_order_id, v_item.product_id, v_batch.batch_id, v_take, v_price, v_mrp);

      INSERT INTO core.stock_movements (
        warehouse_id, product_id, batch_id, movement_type, quantity,
        reference_type, reference_id, moved_at
      )
      VALUES (
        p_warehouse_id, v_item.product_id, v_batch.batch_id, 'SALE', -v_take,
        'ORDER', v_order_id, now()
      );

      v_needed := v_needed - v_take;
    END LOOP;

    IF v_needed > 0 THEN
      RAISE EXCEPTION 'Insufficient eligible stock in warehouse % for product % (short by %)',
        p_warehouse_id, v_item.product_id, v_needed
        USING ERRCODE = '23514';
    END IF;
  END LOOP;

  UPDATE core.orders
  SET total_amount = (
    SELECT COALESCE(SUM(quantity * unit_price), 0.00)
    FROM core.order_items
    WHERE order_id = v_order_id
  )
  WHERE order_id = v_order_id;

  RETURN v_order_id;
END;
$$;

ALTER FUNCTION core.try_place_order(INT, INT, JSONB, INT)
  SECURITY DEFINER SET search_path = core, audit, pg_temp;
ALTER FUNCTION core.receive_goods(BIGINT, JSONB, INT, TEXT)
  SECURITY DEFINER SET search_path = core, pg_temp;
ALTER FUNCTION core.process_return(BIGINT, INT, TEXT)
  SECURITY DEFINER SET search_path = core, pg_temp;

-- Make live views respect caller RLS policies
ALTER VIEW core.v_current_stock   SET (security_invoker = true);
ALTER VIEW core.v_reorder_alerts  SET (security_invoker = true);
ALTER VIEW core.v_expiring_batches SET (security_invoker = true);
ALTER VIEW core.v_order_summary   SET (security_invoker = true);
ALTER VIEW core.v_active_stores   SET (security_invoker = true);
ALTER VIEW core.v_category_paths  SET (security_invoker = true);

-- PII-masked analytics view (runs as owner deliberately so analysts need no direct PII access)
CREATE OR REPLACE VIEW analytics.v_customers_masked AS
SELECT
  customer_id,
  city,
  created_at,
  left(email, 2) || '****@' || split_part(email, '@', 2) AS email_masked,
  'XXXXXX' || right(phone, 4)                           AS phone_masked
FROM core.customers;

COMMENT ON VIEW analytics.v_customers_masked IS 'PII-masked customer view exposing only city, cohort date, and masked email/phone.';
GRANT SELECT ON analytics.v_customers_masked TO nx_analyst, nx_readonly;
