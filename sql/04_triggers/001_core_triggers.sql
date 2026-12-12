-- 001_core_triggers.sql
-- Day 13: Automation triggers for updated_at, negative-stock guard, derived stock_levels sync,
-- generic audit logging, and PO/Order status state machines.
-- IMPORTANT: Must be applied AFTER bulk seeding (make seed) to avoid double-counting stock_levels.

-- 1. Automatic updated_at on core.products
CREATE OR REPLACE FUNCTION core.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_products_updated_at ON core.products;
CREATE TRIGGER trg_products_updated_at
  BEFORE UPDATE ON core.products
  FOR EACH ROW
  EXECUTE FUNCTION core.set_updated_at();

-- 2. Block negative stock before ledger insert (row-locked check)
CREATE OR REPLACE FUNCTION core.block_negative_stock()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  v_current INT;
BEGIN
  IF NEW.quantity < 0 THEN
    SELECT quantity INTO v_current
    FROM core.stock_levels
    WHERE warehouse_id = NEW.warehouse_id
      AND product_id   = NEW.product_id
      AND batch_id     = NEW.batch_id
    FOR UPDATE;

    IF COALESCE(v_current, 0) + NEW.quantity < 0 THEN
      RAISE EXCEPTION 'Insufficient stock: warehouse %, product %, batch %, available %, requested %',
        NEW.warehouse_id, NEW.product_id, NEW.batch_id, COALESCE(v_current, 0), -NEW.quantity
        USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_stock_movements_block_neg ON core.stock_movements;
CREATE TRIGGER trg_stock_movements_block_neg
  BEFORE INSERT ON core.stock_movements
  FOR EACH ROW
  EXECUTE FUNCTION core.block_negative_stock();

-- 3. Synchronize derived core.stock_levels after ledger insert
-- Note: Negative deltas use UPDATE directly because INSERT ... ON CONFLICT evaluates CHECK (quantity >= 0)
-- on the proposed VALUES tuple before conflict detection.
CREATE OR REPLACE FUNCTION core.apply_stock_movement()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.quantity >= 0 THEN
    INSERT INTO core.stock_levels (warehouse_id, product_id, batch_id, quantity, updated_at)
    VALUES (NEW.warehouse_id, NEW.product_id, NEW.batch_id, NEW.quantity, now())
    ON CONFLICT (warehouse_id, product_id, batch_id)
    DO UPDATE SET
      quantity   = core.stock_levels.quantity + EXCLUDED.quantity,
      updated_at = now();
  ELSE
    UPDATE core.stock_levels
    SET quantity   = quantity + NEW.quantity,
        updated_at = now()
    WHERE warehouse_id = NEW.warehouse_id
      AND product_id   = NEW.product_id
      AND batch_id     = NEW.batch_id;
  END IF;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_stock_movements_sync_levels ON core.stock_movements;
CREATE TRIGGER trg_stock_movements_sync_levels
  AFTER INSERT ON core.stock_movements
  FOR EACH ROW
  EXECUTE FUNCTION core.apply_stock_movement();

-- 4. Generic audit trigger for master & workflow tables (excludes 1M-row stock_movements ledger)
CREATE OR REPLACE FUNCTION audit.log_change()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  INSERT INTO audit.change_log (table_name, operation, old_data, new_data)
  VALUES (
    TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
    TG_OP,
    CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) END,
    CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) END
  );
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_products ON core.products;
CREATE TRIGGER trg_audit_products
  AFTER INSERT OR UPDATE OR DELETE ON core.products
  FOR EACH ROW EXECUTE FUNCTION audit.log_change();

DROP TRIGGER IF EXISTS trg_audit_suppliers ON core.suppliers;
CREATE TRIGGER trg_audit_suppliers
  AFTER INSERT OR UPDATE OR DELETE ON core.suppliers
  FOR EACH ROW EXECUTE FUNCTION audit.log_change();

DROP TRIGGER IF EXISTS trg_audit_purchase_orders ON core.purchase_orders;
CREATE TRIGGER trg_audit_purchase_orders
  AFTER INSERT OR UPDATE OR DELETE ON core.purchase_orders
  FOR EACH ROW EXECUTE FUNCTION audit.log_change();

DROP TRIGGER IF EXISTS trg_audit_orders ON core.orders;
CREATE TRIGGER trg_audit_orders
  AFTER INSERT OR UPDATE OR DELETE ON core.orders
  FOR EACH ROW EXECUTE FUNCTION audit.log_change();

-- 5. Purchase Order state machine (Rule #10)
CREATE OR REPLACE FUNCTION core.enforce_po_status_transition()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF (OLD.status = 'DRAFT' AND NEW.status IN ('APPROVED', 'CANCELLED'))
     OR (OLD.status = 'APPROVED' AND NEW.status IN ('PARTIALLY_RECEIVED', 'RECEIVED', 'CANCELLED'))
     OR (OLD.status = 'PARTIALLY_RECEIVED' AND NEW.status = 'RECEIVED') THEN
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'Invalid PO status transition: % -> %', OLD.status, NEW.status
    USING ERRCODE = '23514';
END;
$$;

DROP TRIGGER IF EXISTS trg_po_status_transition ON core.purchase_orders;
CREATE TRIGGER trg_po_status_transition
  BEFORE UPDATE ON core.purchase_orders
  FOR EACH ROW
  WHEN (OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION core.enforce_po_status_transition();

-- 6. Customer Order state machine (Rule #12)
CREATE OR REPLACE FUNCTION core.enforce_order_status_transition()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF (OLD.status = 'PLACED' AND NEW.status IN ('PACKED', 'CANCELLED'))
     OR (OLD.status = 'PACKED' AND NEW.status IN ('OUT_FOR_DELIVERY', 'CANCELLED'))
     OR (OLD.status = 'OUT_FOR_DELIVERY' AND NEW.status IN ('DELIVERED', 'CANCELLED')) THEN
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'Invalid order status transition: % -> %', OLD.status, NEW.status
    USING ERRCODE = '23514';
END;
$$;

DROP TRIGGER IF EXISTS trg_order_status_transition ON core.orders;
CREATE TRIGGER trg_order_status_transition
  BEFORE UPDATE ON core.orders
  FOR EACH ROW
  WHEN (OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION core.enforce_order_status_transition();
