-- 002_workflow_procedures.sql
-- Day 13-15: Transactional procedures and functions for expiry write-offs,
-- atomic FEFO order placement, PO creation, GRN receiving, and customer returns.

CREATE OR REPLACE PROCEDURE core.write_off_expired(p_chunk INT DEFAULT 500)
LANGUAGE plpgsql
AS $$
DECLARE
  r         RECORD;
  v_emp_id  INT;
  v_wastage BIGINT;
  n         INT := 0;
BEGIN
  FOR r IN
    SELECT sl.warehouse_id, sl.product_id, sl.batch_id, sl.quantity, b.unit_cost
    FROM core.stock_levels sl
    INNER JOIN core.batches b ON b.batch_id = sl.batch_id
    WHERE b.expiry_date <= CURRENT_DATE + 2
      AND sl.quantity > 0
  LOOP
    SELECT employee_id INTO v_emp_id
    FROM core.employees
    WHERE warehouse_id = r.warehouse_id
    ORDER BY employee_id
    LIMIT 1;

    INSERT INTO core.wastage_records (
      warehouse_id, product_id, batch_id, quantity, reason, unit_cost_loss, recorded_by, recorded_at
    )
    VALUES (
      r.warehouse_id, r.product_id, r.batch_id, r.quantity, 'NEAR_EXPIRY', r.unit_cost, v_emp_id, now()
    )
    RETURNING wastage_id INTO v_wastage;

    INSERT INTO core.stock_movements (
      warehouse_id, product_id, batch_id, movement_type, quantity,
      reference_type, reference_id, performed_by, notes, moved_at
    )
    VALUES (
      r.warehouse_id, r.product_id, r.batch_id, 'WASTAGE', -r.quantity,
      'WASTAGE', v_wastage, v_emp_id, 'Automated expiry/near-expiry write-off', now()
    );

    n := n + 1;
    IF n % p_chunk = 0 THEN
      COMMIT;
    END IF;
  END LOOP;
END;
$$;

COMMENT ON PROCEDURE core.write_off_expired(INT) IS 'Chunks expiry write-offs (within 2 days of expiry) into transactions using COMMIT.';

CREATE OR REPLACE FUNCTION core.place_order(
  p_customer_id INT,
  p_warehouse_id INT,
  p_items JSONB,
  p_address_id INT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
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

  -- Lock products in deterministic product_id order to avoid deadlocks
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
      AND pp.is_current = TRUE
    LIMIT 1;

    IF v_price IS NULL THEN
      SELECT p.selling_price, p.mrp
      INTO v_price, v_mrp
      FROM core.products p
      WHERE p.product_id = v_item.product_id;
    END IF;

    IF v_price IS NULL THEN
      RAISE EXCEPTION 'Product % not found', v_item.product_id USING ERRCODE = '23503';
    END IF;

    -- FEFO: earliest-expiring eligible batch (> 2 days until expiry) locked with FOR UPDATE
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

COMMENT ON FUNCTION core.place_order(INT, INT, JSONB, INT) IS 'Atomically places a customer order using deterministic lock ordering and FEFO batch allocation (>2 days expiry).';

CREATE OR REPLACE FUNCTION core.try_place_order(
  p_customer_id INT,
  p_warehouse_id INT,
  p_items JSONB,
  p_address_id INT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
  v_order_id BIGINT;
BEGIN
  v_order_id := core.place_order(p_customer_id, p_warehouse_id, p_items, p_address_id);
  RETURN v_order_id;
EXCEPTION WHEN OTHERS THEN
  INSERT INTO audit.order_failures (customer_id, warehouse_id, requested_items, error_message)
  VALUES (p_customer_id, p_warehouse_id, p_items, SQLERRM);
  RETURN NULL;
END;
$$;

COMMENT ON FUNCTION core.try_place_order(INT, INT, JSONB, INT) IS 'Exception-handling wrapper around place_order that logs stock-outs/failures to audit.order_failures and returns NULL.';

CREATE OR REPLACE FUNCTION core.create_purchase_order(
  p_supplier_id INT,
  p_warehouse_id INT,
  p_items JSONB,
  p_created_by INT DEFAULT NULL,
  p_expected_days INT DEFAULT 2
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
  v_po_id      BIGINT;
  v_po_no      VARCHAR(40);
  v_emp_id     INT;
  v_item       RECORD;
  v_cost       NUMERIC(12,2);
BEGIN
  v_emp_id := p_created_by;
  IF v_emp_id IS NULL THEN
    SELECT employee_id INTO v_emp_id
    FROM core.employees
    WHERE warehouse_id = p_warehouse_id
    ORDER BY employee_id
    LIMIT 1;
  END IF;

  v_po_no := 'PO-LIVE-' || nextval('core.po_number_seq');

  INSERT INTO core.purchase_orders (
    po_number, supplier_id, warehouse_id, created_by, status, expected_delivery_date, ordered_at
  )
  VALUES (
    v_po_no, p_supplier_id, p_warehouse_id, v_emp_id, 'DRAFT', CURRENT_DATE + p_expected_days, now()
  )
  RETURNING po_id INTO v_po_id;

  FOR v_item IN
    SELECT
      (e->>'product_id')::INT AS product_id,
      (e->>'qty')::INT AS qty,
      (e->>'unit_cost')::NUMERIC(12,2) AS unit_cost
    FROM jsonb_array_elements(p_items) e
  LOOP
    v_cost := v_item.unit_cost;
    IF v_cost IS NULL THEN
      SELECT contract_cost INTO v_cost
      FROM core.supplier_products
      WHERE supplier_id = p_supplier_id
        AND product_id  = v_item.product_id
        AND is_current  = TRUE
      LIMIT 1;
    END IF;

    IF v_cost IS NULL THEN
      SELECT ROUND((mrp * 0.70)::numeric, 2) INTO v_cost
      FROM core.products
      WHERE product_id = v_item.product_id;
    END IF;

    INSERT INTO core.purchase_order_items (po_id, product_id, ordered_qty, received_qty, unit_cost)
    VALUES (v_po_id, v_item.product_id, v_item.qty, 0, v_cost);
  END LOOP;

  RETURN v_po_id;
END;
$$;

COMMENT ON FUNCTION core.create_purchase_order(INT, INT, JSONB, INT, INT) IS 'Creates a DRAFT purchase order with line items.';

CREATE OR REPLACE FUNCTION core.receive_goods(
  p_po_id BIGINT,
  p_lines JSONB,
  p_received_by INT DEFAULT NULL,
  p_invoice_no TEXT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
  v_po          RECORD;
  v_grn_id      BIGINT;
  v_grn_no      VARCHAR(40);
  v_emp_id      INT;
  v_line        RECORD;
  v_po_item     RECORD;
  v_batch_id    INT;
  v_cost        NUMERIC(12,2);
  v_bcode       VARCHAR(50);
  v_mfg         DATE;
  v_exp         DATE;
  v_all_done    BOOLEAN;
BEGIN
  SELECT po_id, warehouse_id, status
  INTO v_po
  FROM core.purchase_orders
  WHERE po_id = p_po_id
  FOR UPDATE;

  IF v_po.po_id IS NULL THEN
    RAISE EXCEPTION 'Purchase order % not found', p_po_id;
  END IF;

  IF v_po.status NOT IN ('APPROVED', 'PARTIALLY_RECEIVED') THEN
    RAISE EXCEPTION 'Cannot receive goods for PO % in status %', p_po_id, v_po.status;
  END IF;

  v_emp_id := p_received_by;
  IF v_emp_id IS NULL THEN
    SELECT employee_id INTO v_emp_id
    FROM core.employees
    WHERE warehouse_id = v_po.warehouse_id
    ORDER BY employee_id
    LIMIT 1;
  END IF;

  v_grn_no := 'GRN-LIVE-' || nextval('core.grn_number_seq');

  INSERT INTO core.grns (
    grn_number, po_id, warehouse_id, received_by, supplier_invoice_no, received_at
  )
  VALUES (
    v_grn_no, p_po_id, v_po.warehouse_id, v_emp_id, COALESCE(p_invoice_no, 'INV-' || v_grn_no), now()
  )
  RETURNING grn_id INTO v_grn_id;

  FOR v_line IN
    SELECT
      (e->>'product_id')::INT AS product_id,
      (e->>'qty')::INT AS qty,
      COALESCE((e->>'rejected_qty')::INT, 0) AS rejected_qty,
      NULLIF(e->>'batch_code', '') AS batch_code,
      (e->>'mfg_date')::DATE AS mfg_date,
      (e->>'expiry_date')::DATE AS expiry_date,
      (e->>'unit_cost')::NUMERIC(12,2) AS unit_cost
    FROM jsonb_array_elements(p_lines) e
  LOOP
    SELECT po_item_id, ordered_qty, received_qty, unit_cost
    INTO v_po_item
    FROM core.purchase_order_items
    WHERE po_id = p_po_id AND product_id = v_line.product_id
    FOR UPDATE;

    IF v_po_item.po_item_id IS NULL THEN
      RAISE EXCEPTION 'Product % is not on PO %', v_line.product_id, p_po_id;
    END IF;

    IF v_po_item.received_qty + v_line.qty > CEIL(v_po_item.ordered_qty * 1.05)::INT THEN
      RAISE EXCEPTION 'Over-receipt > 5%% tolerance on PO % product % (ordered %, already received %, new %)',
        p_po_id, v_line.product_id, v_po_item.ordered_qty, v_po_item.received_qty, v_line.qty
        USING ERRCODE = '23514';
    END IF;

    v_cost := COALESCE(v_line.unit_cost, v_po_item.unit_cost);
    v_mfg  := COALESCE(v_line.mfg_date, CURRENT_DATE - 1);
    v_exp  := COALESCE(v_line.expiry_date, CURRENT_DATE + 90);
    v_bcode := COALESCE(v_line.batch_code, 'B-LIVE-' || v_line.product_id || '-' || nextval('core.batch_seq'));

    INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
    VALUES (v_line.product_id, v_bcode, v_mfg, v_exp, v_cost)
    ON CONFLICT (product_id, batch_code)
    DO UPDATE SET unit_cost = EXCLUDED.unit_cost
    RETURNING batch_id INTO v_batch_id;

    UPDATE core.purchase_order_items
    SET received_qty = received_qty + v_line.qty
    WHERE po_item_id = v_po_item.po_item_id;

    INSERT INTO core.grn_items (grn_id, po_item_id, batch_id, received_qty, rejected_qty, unit_cost)
    VALUES (v_grn_id, v_po_item.po_item_id, v_batch_id, v_line.qty, v_line.rejected_qty, v_cost);

    INSERT INTO core.stock_movements (
      warehouse_id, product_id, batch_id, movement_type, quantity,
      reference_type, reference_id, performed_by, moved_at
    )
    VALUES (
      v_po.warehouse_id, v_line.product_id, v_batch_id, 'PURCHASE_RECEIPT', v_line.qty,
      'GRN', v_grn_id, v_emp_id, now()
    );
  END LOOP;

  SELECT NOT EXISTS (
    SELECT 1 FROM core.purchase_order_items
    WHERE po_id = p_po_id AND received_qty < ordered_qty
  ) INTO v_all_done;

  UPDATE core.purchase_orders
  SET status = CASE WHEN v_all_done THEN 'RECEIVED' ELSE 'PARTIALLY_RECEIVED' END
  WHERE po_id = p_po_id;

  RETURN v_grn_id;
END;
$$;

COMMENT ON FUNCTION core.receive_goods(BIGINT, JSONB, INT, TEXT) IS 'Validates <=5% tolerance, creates GRN & batch, books PURCHASE_RECEIPT movement, and transitions PO status.';

CREATE OR REPLACE FUNCTION core.process_return(
  p_order_item_id BIGINT,
  p_qty INT,
  p_reason TEXT DEFAULT 'Customer return'
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
  v_oi            RECORD;
  v_prev_returned INT;
  v_return_id     BIGINT;
  v_return_no     VARCHAR(40);
BEGIN
  IF p_qty <= 0 THEN
    RAISE EXCEPTION 'Return quantity must be positive' USING ERRCODE = '22023';
  END IF;

  SELECT
    oi.order_item_id, oi.order_id, oi.product_id, oi.batch_id, oi.quantity, oi.unit_price,
    o.warehouse_id, o.status, o.placed_at, o.delivered_at,
    c.is_returnable, c.return_window_days
  INTO v_oi
  FROM core.order_items oi
  INNER JOIN core.orders o     ON o.order_id     = oi.order_id
  INNER JOIN core.products p   ON p.product_id   = oi.product_id
  INNER JOIN core.categories c ON c.category_id  = p.category_id
  WHERE oi.order_item_id = p_order_item_id;

  IF v_oi.order_item_id IS NULL THEN
    RAISE EXCEPTION 'Order item % not found', p_order_item_id;
  END IF;

  IF NOT v_oi.is_returnable THEN
    RAISE EXCEPTION 'Product % belongs to a non-returnable category', v_oi.product_id;
  END IF;

  IF v_oi.status <> 'DELIVERED' THEN
    RAISE EXCEPTION 'Cannot return an order in status % (must be DELIVERED)', v_oi.status;
  END IF;

  IF v_oi.delivered_at IS NOT NULL
     AND (CURRENT_DATE - v_oi.delivered_at::date) > v_oi.return_window_days THEN
    RAISE EXCEPTION 'Return window of % days has expired', v_oi.return_window_days;
  END IF;

  SELECT COALESCE(SUM(ri.quantity), 0)::INT
  INTO v_prev_returned
  FROM core.return_items ri
  WHERE ri.order_item_id = p_order_item_id;

  IF v_prev_returned + p_qty > v_oi.quantity THEN
    RAISE EXCEPTION 'Cannot return % units (purchased %, already returned %)',
      p_qty, v_oi.quantity, v_prev_returned;
  END IF;

  v_return_no := 'RET-LIVE-' || nextval('core.return_number_seq');

  INSERT INTO core.returns (return_number, order_id, status, requested_at, processed_at)
  VALUES (v_return_no, v_oi.order_id, 'REFUNDED', now(), now())
  RETURNING return_id INTO v_return_id;

  INSERT INTO core.return_items (return_id, order_item_id, quantity, reason, refund_amount)
  VALUES (v_return_id, p_order_item_id, p_qty, p_reason, p_qty * v_oi.unit_price);

  INSERT INTO core.stock_movements (
    warehouse_id, product_id, batch_id, movement_type, quantity,
    reference_type, reference_id, moved_at
  )
  VALUES (
    v_oi.warehouse_id, v_oi.product_id, v_oi.batch_id, 'RETURN', p_qty,
    'RETURN', v_return_id, now()
  );

  RETURN v_return_id;
END;
$$;

COMMENT ON FUNCTION core.process_return(BIGINT, INT, TEXT) IS 'Validates category returnability and return window, records return, and restores batch stock via RETURN ledger entry.';
