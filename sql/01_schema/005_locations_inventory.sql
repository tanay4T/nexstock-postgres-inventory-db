-- 005_locations_inventory.sql
-- Locations, operations staff, batches, stock_levels, partitioned stock_movements ledger, transfers, wastage, reorder alerts.

CREATE TABLE core.warehouses (
  warehouse_id      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  warehouse_code    VARCHAR(30) NOT NULL CONSTRAINT uq_warehouses_code UNIQUE,
  name              VARCHAR(120) NOT NULL,
  warehouse_type    VARCHAR(20) NOT NULL
                      CONSTRAINT chk_warehouses_type CHECK (warehouse_type IN ('CENTRAL', 'DARK_STORE')),
  city              VARCHAR(80) NOT NULL,
  locality          VARCHAR(100) NOT NULL,
  service_radius_km NUMERIC(4,1) NOT NULL DEFAULT 3.0 CHECK (service_radius_km > 0),
  is_active         BOOLEAN NOT NULL DEFAULT TRUE,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.warehouses IS 'Central fulfillment center and hyperlocal quick-commerce dark stores.';
COMMENT ON COLUMN core.warehouses.warehouse_id IS 'Surrogate primary key for warehouse or dark store.';
COMMENT ON COLUMN core.warehouses.warehouse_code IS 'Unique store/hub code (e.g., CW-MUM-01, DS-MUM-01).';
COMMENT ON COLUMN core.warehouses.name IS 'Human-readable store or warehouse name.';
COMMENT ON COLUMN core.warehouses.warehouse_type IS 'CENTRAL hub or DARK_STORE micro-fulfillment center.';
COMMENT ON COLUMN core.warehouses.city IS 'Metropolitan city where facility operates.';
COMMENT ON COLUMN core.warehouses.locality IS 'Neighborhood served by the facility.';
COMMENT ON COLUMN core.warehouses.service_radius_km IS 'Delivery catchment radius in kilometers.';
COMMENT ON COLUMN core.warehouses.is_active IS 'Whether facility is operational.';
COMMENT ON COLUMN core.warehouses.created_at IS 'Timestamp when warehouse record was created.';

CREATE TABLE core.employees (
  employee_id  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  warehouse_id INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  full_name    VARCHAR(120) NOT NULL,
  role         VARCHAR(30) NOT NULL
                 CONSTRAINT chk_employees_role CHECK (role IN ('STORE_MANAGER', 'PICKER', 'RECEIVER', 'ADMIN')),
  db_username  VARCHAR(63) CONSTRAINT uq_employees_db_username UNIQUE,
  is_active    BOOLEAN NOT NULL DEFAULT TRUE,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.employees IS 'Internal warehouse staff (store managers, pickers, receivers, admins).';
COMMENT ON COLUMN core.employees.employee_id IS 'Surrogate primary key for employee.';
COMMENT ON COLUMN core.employees.warehouse_id IS 'Assigned warehouse or dark store.';
COMMENT ON COLUMN core.employees.full_name IS 'Employee full name.';
COMMENT ON COLUMN core.employees.role IS 'Operational role used for workflow tracking and RLS.';
COMMENT ON COLUMN core.employees.db_username IS 'Optional PostgreSQL login role name mapped for Row-Level Security.';
COMMENT ON COLUMN core.employees.is_active IS 'Whether employee is currently employed.';
COMMENT ON COLUMN core.employees.created_at IS 'Timestamp when employee record was created.';

CREATE TABLE core.delivery_riders (
  rider_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  warehouse_id INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  full_name    VARCHAR(120) NOT NULL,
  phone        VARCHAR(20) NOT NULL CONSTRAINT uq_riders_phone UNIQUE,
  vehicle_type VARCHAR(20) NOT NULL DEFAULT 'EV_SCOOTER'
                 CONSTRAINT chk_riders_vehicle CHECK (vehicle_type IN ('BICYCLE', 'EV_SCOOTER', 'MOTORCYCLE')),
  is_available BOOLEAN NOT NULL DEFAULT TRUE,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.delivery_riders IS 'Last-mile delivery riders attached to dark stores.';
COMMENT ON COLUMN core.delivery_riders.rider_id IS 'Surrogate primary key for delivery rider.';
COMMENT ON COLUMN core.delivery_riders.warehouse_id IS 'Home dark store for rider dispatch.';
COMMENT ON COLUMN core.delivery_riders.full_name IS 'Rider full name.';
COMMENT ON COLUMN core.delivery_riders.phone IS 'Unique contact phone number.';
COMMENT ON COLUMN core.delivery_riders.vehicle_type IS 'Last-mile vehicle class.';
COMMENT ON COLUMN core.delivery_riders.is_available IS 'Whether rider is available for dispatch.';
COMMENT ON COLUMN core.delivery_riders.created_at IS 'Timestamp when rider record was created.';

CREATE TABLE core.batches (
  batch_id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id  INT NOT NULL REFERENCES core.products(product_id),
  batch_code  VARCHAR(50) NOT NULL,
  mfg_date    DATE NOT NULL,
  expiry_date DATE NOT NULL,
  unit_cost   core.money_inr NOT NULL CHECK (unit_cost > 0),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_batches_product_code UNIQUE (product_id, batch_code),
  CONSTRAINT uq_batches_id_product UNIQUE (batch_id, product_id),
  CONSTRAINT chk_batches_expiry_after_mfg CHECK (expiry_date > mfg_date)
);

COMMENT ON TABLE core.batches IS 'Manufacturing lots per SKU with manufacture and expiry dates for FEFO.';
COMMENT ON COLUMN core.batches.batch_id IS 'Surrogate primary key for batch.';
COMMENT ON COLUMN core.batches.product_id IS 'Product SKU belonging to this batch.';
COMMENT ON COLUMN core.batches.batch_code IS 'Manufacturer lot/batch code unique within a SKU.';
COMMENT ON COLUMN core.batches.mfg_date IS 'Manufacture date printed on pack.';
COMMENT ON COLUMN core.batches.expiry_date IS 'Best-before / expiry date; must be strictly after mfg_date.';
COMMENT ON COLUMN core.batches.unit_cost IS 'Landed procurement cost per unit for this batch.';
COMMENT ON COLUMN core.batches.created_at IS 'Timestamp when batch was registered.';

-- Complete cross-domain FKs for 004_supply.sql tables
ALTER TABLE core.purchase_orders
  ADD CONSTRAINT fk_po_warehouses FOREIGN KEY (warehouse_id) REFERENCES core.warehouses(warehouse_id),
  ADD CONSTRAINT fk_po_created_by FOREIGN KEY (created_by) REFERENCES core.employees(employee_id);

ALTER TABLE core.grns
  ADD CONSTRAINT fk_grns_warehouses FOREIGN KEY (warehouse_id) REFERENCES core.warehouses(warehouse_id),
  ADD CONSTRAINT fk_grns_received_by FOREIGN KEY (received_by) REFERENCES core.employees(employee_id);

ALTER TABLE core.grn_items
  ADD CONSTRAINT fk_grn_items_batches FOREIGN KEY (batch_id) REFERENCES core.batches(batch_id);

CREATE TABLE core.stock_levels (
  warehouse_id      INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  product_id        INT NOT NULL REFERENCES core.products(product_id),
  batch_id          INT NOT NULL,
  quantity          INT NOT NULL DEFAULT 0 CHECK (quantity >= 0),
  reserved_quantity INT NOT NULL DEFAULT 0 CHECK (reserved_quantity >= 0 AND reserved_quantity <= quantity),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (warehouse_id, product_id, batch_id),
  CONSTRAINT fk_stock_levels_batch_product
    FOREIGN KEY (batch_id, product_id) REFERENCES core.batches(batch_id, product_id)
);

COMMENT ON TABLE core.stock_levels IS 'Current non-negative stock balance per warehouse, product, and batch derived from stock_movements.';
COMMENT ON COLUMN core.stock_levels.warehouse_id IS 'Warehouse or dark store holding the stock.';
COMMENT ON COLUMN core.stock_levels.product_id IS 'Product SKU.';
COMMENT ON COLUMN core.stock_levels.batch_id IS 'Batch ID matching product_id.';
COMMENT ON COLUMN core.stock_levels.quantity IS 'Total physical units on hand; never negative.';
COMMENT ON COLUMN core.stock_levels.reserved_quantity IS 'Units allocated to active placed/packed orders.';
COMMENT ON COLUMN core.stock_levels.updated_at IS 'Timestamp of last balance update.';

CREATE TABLE core.stock_movements (
  movement_id    BIGINT GENERATED ALWAYS AS IDENTITY,
  warehouse_id   INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  product_id     INT NOT NULL REFERENCES core.products(product_id),
  batch_id       INT NOT NULL,
  movement_type  core.movement_type NOT NULL,
  quantity       INT NOT NULL,
  reference_type VARCHAR(30),
  reference_id   BIGINT,
  performed_by   INT REFERENCES core.employees(employee_id),
  notes          TEXT,
  moved_at       TIMESTAMPTZ NOT NULL,
  PRIMARY KEY (movement_id, moved_at),
  CONSTRAINT fk_stock_movements_batch_product
    FOREIGN KEY (batch_id, product_id) REFERENCES core.batches(batch_id, product_id),
  CONSTRAINT chk_stock_movements_signed_qty CHECK (
    (movement_type IN ('SALE', 'TRANSFER_OUT', 'WASTAGE') AND quantity < 0) OR
    (movement_type IN ('PURCHASE_RECEIPT', 'RETURN', 'TRANSFER_IN') AND quantity > 0) OR
    (movement_type = 'ADJUSTMENT' AND quantity <> 0)
  )
) PARTITION BY RANGE (moved_at);

COMMENT ON TABLE core.stock_movements IS 'Append-only inventory movement ledger partitioned monthly by moved_at.';
COMMENT ON COLUMN core.stock_movements.movement_id IS 'Surrogate identity key (composite PK with moved_at).';
COMMENT ON COLUMN core.stock_movements.warehouse_id IS 'Facility where inventory changed.';
COMMENT ON COLUMN core.stock_movements.product_id IS 'Product SKU moved.';
COMMENT ON COLUMN core.stock_movements.batch_id IS 'Batch ID moved.';
COMMENT ON COLUMN core.stock_movements.movement_type IS 'Fixed enum classifying inbound, outbound, or adjustment flow.';
COMMENT ON COLUMN core.stock_movements.quantity IS 'Signed unit delta: positive for inbound, negative for outbound.';
COMMENT ON COLUMN core.stock_movements.reference_type IS 'Source document type (GRN, ORDER, TRANSFER, WASTAGE, RETURN, ADJUSTMENT).';
COMMENT ON COLUMN core.stock_movements.reference_id IS 'Primary key of the originating operational document.';
COMMENT ON COLUMN core.stock_movements.performed_by IS 'Employee who executed or authorized the movement.';
COMMENT ON COLUMN core.stock_movements.notes IS 'Optional operational remarks.';
COMMENT ON COLUMN core.stock_movements.moved_at IS 'Event timestamp and monthly range partition key.';

CREATE TABLE core.stock_transfers (
  transfer_id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  transfer_number   VARCHAR(40) NOT NULL CONSTRAINT uq_transfers_number UNIQUE,
  from_warehouse_id INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  to_warehouse_id   INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  initiated_by      INT NOT NULL REFERENCES core.employees(employee_id),
  status            VARCHAR(20) NOT NULL DEFAULT 'INITIATED'
                      CONSTRAINT chk_transfers_status CHECK (status IN ('INITIATED', 'IN_TRANSIT', 'RECEIVED', 'CANCELLED')),
  shipped_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  received_at       TIMESTAMPTZ,
  CONSTRAINT chk_transfers_distinct_warehouses CHECK (from_warehouse_id <> to_warehouse_id)
);

COMMENT ON TABLE core.stock_transfers IS 'Inter-warehouse stock transfer headers (Central Warehouse -> Dark Store).';
COMMENT ON COLUMN core.stock_transfers.transfer_id IS 'Surrogate primary key for stock transfer.';
COMMENT ON COLUMN core.stock_transfers.transfer_number IS 'Unique transfer manifest number.';
COMMENT ON COLUMN core.stock_transfers.from_warehouse_id IS 'Source warehouse dispatching stock.';
COMMENT ON COLUMN core.stock_transfers.to_warehouse_id IS 'Destination warehouse receiving stock.';
COMMENT ON COLUMN core.stock_transfers.initiated_by IS 'Employee who created the transfer.';
COMMENT ON COLUMN core.stock_transfers.status IS 'Transfer workflow state.';
COMMENT ON COLUMN core.stock_transfers.shipped_at IS 'Timestamp when transfer left source facility.';
COMMENT ON COLUMN core.stock_transfers.received_at IS 'Timestamp when transfer was acknowledged at destination.';

CREATE TABLE core.stock_transfer_items (
  transfer_item_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  transfer_id      BIGINT NOT NULL REFERENCES core.stock_transfers(transfer_id),
  product_id       INT NOT NULL REFERENCES core.products(product_id),
  batch_id         INT NOT NULL,
  quantity         INT NOT NULL CHECK (quantity > 0),
  CONSTRAINT fk_transfer_items_batch_product
    FOREIGN KEY (batch_id, product_id) REFERENCES core.batches(batch_id, product_id)
);

COMMENT ON TABLE core.stock_transfer_items IS 'Batch-level SKU quantities included in a stock transfer.';
COMMENT ON COLUMN core.stock_transfer_items.transfer_item_id IS 'Surrogate primary key for transfer line item.';
COMMENT ON COLUMN core.stock_transfer_items.transfer_id IS 'Parent transfer header ID.';
COMMENT ON COLUMN core.stock_transfer_items.product_id IS 'Transferred SKU.';
COMMENT ON COLUMN core.stock_transfer_items.batch_id IS 'Specific batch transferred.';
COMMENT ON COLUMN core.stock_transfer_items.quantity IS 'Positive units transferred.';

CREATE TABLE core.wastage_records (
  wastage_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  warehouse_id   INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  product_id     INT NOT NULL REFERENCES core.products(product_id),
  batch_id       INT NOT NULL,
  quantity       INT NOT NULL CHECK (quantity > 0),
  reason         VARCHAR(30) NOT NULL
                   CONSTRAINT chk_wastage_reason CHECK (reason IN ('EXPIRED', 'NEAR_EXPIRY', 'DAMAGED', 'THEFT')),
  unit_cost_loss core.money_inr NOT NULL,
  recorded_by    INT NOT NULL REFERENCES core.employees(employee_id),
  recorded_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT fk_wastage_batch_product
    FOREIGN KEY (batch_id, product_id) REFERENCES core.batches(batch_id, product_id)
);

COMMENT ON TABLE core.wastage_records IS 'Inventory shrinkage write-offs due to expiry, near-expiry quarantine, damage, or theft.';
COMMENT ON COLUMN core.wastage_records.wastage_id IS 'Surrogate primary key for wastage record.';
COMMENT ON COLUMN core.wastage_records.warehouse_id IS 'Facility incurring the shrinkage.';
COMMENT ON COLUMN core.wastage_records.product_id IS 'Wasted product SKU.';
COMMENT ON COLUMN core.wastage_records.batch_id IS 'Batch written off.';
COMMENT ON COLUMN core.wastage_records.quantity IS 'Positive unit count written off (matches negative WASTAGE ledger entry).';
COMMENT ON COLUMN core.wastage_records.reason IS 'Shrinkage category.';
COMMENT ON COLUMN core.wastage_records.unit_cost_loss IS 'Cost per unit at write-off time.';
COMMENT ON COLUMN core.wastage_records.recorded_by IS 'Employee logging the wastage.';
COMMENT ON COLUMN core.wastage_records.recorded_at IS 'Timestamp when wastage was recorded.';

CREATE TABLE core.reorder_alerts (
  alert_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  warehouse_id  INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  product_id    INT NOT NULL REFERENCES core.products(product_id),
  available_qty INT NOT NULL CHECK (available_qty >= 0),
  reorder_level INT NOT NULL CHECK (reorder_level >= 0),
  status        VARCHAR(20) NOT NULL DEFAULT 'OPEN'
                  CONSTRAINT chk_reorder_alerts_status CHECK (status IN ('OPEN', 'ACKNOWLEDGED', 'RESOLVED')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at   TIMESTAMPTZ
);

COMMENT ON TABLE core.reorder_alerts IS 'Low-stock alerts generated when warehouse stock drops below product reorder_level.';
COMMENT ON COLUMN core.reorder_alerts.alert_id IS 'Surrogate primary key for reorder alert.';
COMMENT ON COLUMN core.reorder_alerts.warehouse_id IS 'Store or warehouse below threshold.';
COMMENT ON COLUMN core.reorder_alerts.product_id IS 'Product SKU below threshold.';
COMMENT ON COLUMN core.reorder_alerts.available_qty IS 'Available stock when alert triggered.';
COMMENT ON COLUMN core.reorder_alerts.reorder_level IS 'Threshold configured on product.';
COMMENT ON COLUMN core.reorder_alerts.status IS 'Alert lifecycle state.';
COMMENT ON COLUMN core.reorder_alerts.created_at IS 'Timestamp when alert opened.';
COMMENT ON COLUMN core.reorder_alerts.resolved_at IS 'Timestamp when replenishment resolved the alert.';
