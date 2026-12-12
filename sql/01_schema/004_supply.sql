-- 004_supply.sql
-- Supply chain tables: suppliers, supplier_products, purchase_orders, purchase_order_items, grns, grn_items.
-- Cross-domain FKs to warehouses, employees, and batches are attached in 005_locations_inventory.sql.

CREATE TABLE core.suppliers (
  supplier_id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  supplier_code  VARCHAR(30) NOT NULL CONSTRAINT uq_suppliers_code UNIQUE,
  name           VARCHAR(150) NOT NULL,
  gstin          VARCHAR(15) NOT NULL CONSTRAINT uq_suppliers_gstin UNIQUE,
  lead_time_days SMALLINT NOT NULL DEFAULT 2 CHECK (lead_time_days >= 0),
  is_active      BOOLEAN NOT NULL DEFAULT TRUE,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.suppliers IS 'Vendors supplying inventory to NexStock central warehouse.';
COMMENT ON COLUMN core.suppliers.supplier_id IS 'Surrogate primary key for supplier.';
COMMENT ON COLUMN core.suppliers.supplier_code IS 'Unique business code for supplier.';
COMMENT ON COLUMN core.suppliers.name IS 'Registered legal or trade name of supplier.';
COMMENT ON COLUMN core.suppliers.gstin IS 'Unique 15-character GST Identification Number.';
COMMENT ON COLUMN core.suppliers.lead_time_days IS 'Contracted delivery lead time in days.';
COMMENT ON COLUMN core.suppliers.is_active IS 'Whether supplier is active for new purchase orders.';
COMMENT ON COLUMN core.suppliers.created_at IS 'Timestamp when supplier record was created.';

CREATE TABLE core.supplier_products (
  supplier_product_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  supplier_id         INT NOT NULL REFERENCES core.suppliers(supplier_id),
  product_id          INT NOT NULL REFERENCES core.products(product_id),
  contract_cost       core.money_inr NOT NULL CHECK (contract_cost > 0),
  min_order_qty       INT NOT NULL DEFAULT 1 CHECK (min_order_qty > 0),
  valid_from          DATE NOT NULL DEFAULT CURRENT_DATE,
  valid_to            DATE,
  is_current          BOOLEAN NOT NULL DEFAULT TRUE,
  CONSTRAINT chk_supplier_products_window CHECK (valid_to IS NULL OR valid_to > valid_from),
  CONSTRAINT excl_supplier_products_no_overlap EXCLUDE USING gist (
    supplier_id WITH =,
    product_id WITH =,
    daterange(valid_from, COALESCE(valid_to, 'infinity'::date), '[)') WITH &&
  )
);

COMMENT ON TABLE core.supplier_products IS 'SCD Type 2 contract cost and MOQ history per supplier and SKU.';
COMMENT ON COLUMN core.supplier_products.supplier_product_id IS 'Surrogate primary key for supplier-product contract.';
COMMENT ON COLUMN core.supplier_products.supplier_id IS 'Supplier reference.';
COMMENT ON COLUMN core.supplier_products.product_id IS 'Product SKU reference.';
COMMENT ON COLUMN core.supplier_products.contract_cost IS 'Agreed unit purchase cost in INR.';
COMMENT ON COLUMN core.supplier_products.min_order_qty IS 'Minimum order quantity per PO line.';
COMMENT ON COLUMN core.supplier_products.valid_from IS 'Inclusive contract start date.';
COMMENT ON COLUMN core.supplier_products.valid_to IS 'Exclusive contract end date; NULL when active.';
COMMENT ON COLUMN core.supplier_products.is_current IS 'True for the active contract price.';

CREATE TABLE core.purchase_orders (
  po_id                  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  po_number              VARCHAR(40) NOT NULL CONSTRAINT uq_po_number UNIQUE,
  supplier_id            INT NOT NULL REFERENCES core.suppliers(supplier_id),
  warehouse_id           INT NOT NULL,
  created_by             INT NOT NULL,
  status                 VARCHAR(25) NOT NULL DEFAULT 'DRAFT'
                           CONSTRAINT chk_po_status CHECK (status IN ('DRAFT','APPROVED','PARTIALLY_RECEIVED','RECEIVED','CANCELLED')),
  expected_delivery_date DATE NOT NULL,
  ordered_at             TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.purchase_orders IS 'Purchase orders placed with suppliers for warehouse replenishment.';
COMMENT ON COLUMN core.purchase_orders.po_id IS 'Surrogate primary key for purchase order.';
COMMENT ON COLUMN core.purchase_orders.po_number IS 'Unique human-readable PO number.';
COMMENT ON COLUMN core.purchase_orders.supplier_id IS 'Supplier fulfilling this PO.';
COMMENT ON COLUMN core.purchase_orders.warehouse_id IS 'Receiving warehouse ID (usually central warehouse).';
COMMENT ON COLUMN core.purchase_orders.created_by IS 'Employee ID who raised the PO.';
COMMENT ON COLUMN core.purchase_orders.status IS 'Workflow state: DRAFT -> APPROVED -> PARTIALLY_RECEIVED -> RECEIVED or CANCELLED.';
COMMENT ON COLUMN core.purchase_orders.expected_delivery_date IS 'Promised supplier delivery date.';
COMMENT ON COLUMN core.purchase_orders.ordered_at IS 'Timestamp when PO was created.';

CREATE TABLE core.purchase_order_items (
  po_item_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  po_id        BIGINT NOT NULL REFERENCES core.purchase_orders(po_id),
  product_id   INT NOT NULL REFERENCES core.products(product_id),
  ordered_qty  INT NOT NULL CHECK (ordered_qty > 0),
  received_qty INT NOT NULL DEFAULT 0,
  unit_cost    core.money_inr NOT NULL CHECK (unit_cost > 0),
  CONSTRAINT uq_po_items_po_product UNIQUE (po_id, product_id),
  CONSTRAINT chk_po_items_tolerance CHECK (
    received_qty >= 0 AND received_qty <= CEIL(ordered_qty * 1.05)::INT
  )
);

COMMENT ON TABLE core.purchase_order_items IS 'Line items on a purchase order; enforces 5% over-receipt tolerance.';
COMMENT ON COLUMN core.purchase_order_items.po_item_id IS 'Surrogate primary key for PO line item.';
COMMENT ON COLUMN core.purchase_order_items.po_id IS 'Parent purchase order ID.';
COMMENT ON COLUMN core.purchase_order_items.product_id IS 'Ordered product SKU.';
COMMENT ON COLUMN core.purchase_order_items.ordered_qty IS 'Units ordered from supplier.';
COMMENT ON COLUMN core.purchase_order_items.received_qty IS 'Cumulative accepted units received; capped at 105% of ordered_qty.';
COMMENT ON COLUMN core.purchase_order_items.unit_cost IS 'Contracted unit cost at time of PO.';

CREATE TABLE core.grns (
  grn_id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  grn_number          VARCHAR(40) NOT NULL CONSTRAINT uq_grns_number UNIQUE,
  po_id               BIGINT NOT NULL REFERENCES core.purchase_orders(po_id),
  warehouse_id        INT NOT NULL,
  received_by         INT NOT NULL,
  supplier_invoice_no VARCHAR(60) NOT NULL,
  received_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.grns IS 'Goods Received Notes created when physical supplier deliveries arrive.';
COMMENT ON COLUMN core.grns.grn_id IS 'Surrogate primary key for GRN.';
COMMENT ON COLUMN core.grns.grn_number IS 'Unique GRN document number.';
COMMENT ON COLUMN core.grns.po_id IS 'Purchase order against which goods were received.';
COMMENT ON COLUMN core.grns.warehouse_id IS 'Warehouse receiving the shipment.';
COMMENT ON COLUMN core.grns.received_by IS 'Employee ID verifying physical receipt.';
COMMENT ON COLUMN core.grns.supplier_invoice_no IS 'Supplier challan or tax invoice reference.';
COMMENT ON COLUMN core.grns.received_at IS 'Timestamp of physical receipt.';

CREATE TABLE core.grn_items (
  grn_item_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  grn_id       BIGINT NOT NULL REFERENCES core.grns(grn_id),
  po_item_id   BIGINT NOT NULL REFERENCES core.purchase_order_items(po_item_id),
  batch_id     INT NOT NULL,
  received_qty INT NOT NULL CHECK (received_qty > 0),
  rejected_qty INT NOT NULL DEFAULT 0 CHECK (rejected_qty >= 0),
  unit_cost    core.money_inr NOT NULL CHECK (unit_cost > 0)
);

COMMENT ON TABLE core.grn_items IS 'Batch-level accepted and rejected quantities per GRN delivery.';
COMMENT ON COLUMN core.grn_items.grn_item_id IS 'Surrogate primary key for GRN line item.';
COMMENT ON COLUMN core.grn_items.grn_id IS 'Parent GRN header ID.';
COMMENT ON COLUMN core.grn_items.po_item_id IS 'Linked purchase order line item.';
COMMENT ON COLUMN core.grn_items.batch_id IS 'Batch created or received for this delivery line.';
COMMENT ON COLUMN core.grn_items.received_qty IS 'Accepted units booked into inventory.';
COMMENT ON COLUMN core.grn_items.rejected_qty IS 'Damaged or short-dated units rejected at dock.';
COMMENT ON COLUMN core.grn_items.unit_cost IS 'Actual billed unit cost on receipt.';
