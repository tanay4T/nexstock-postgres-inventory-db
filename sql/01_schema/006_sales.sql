-- 006_sales.sql
-- Customer, address, order, order_item, payment, and return tables.

CREATE TABLE core.customers (
  customer_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  full_name   VARCHAR(120) NOT NULL,
  phone       VARCHAR(20) NOT NULL CONSTRAINT uq_customers_phone UNIQUE,
  email       VARCHAR(150) CONSTRAINT uq_customers_email UNIQUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.customers IS 'Registered NexStock quick-commerce customers.';
COMMENT ON COLUMN core.customers.customer_id IS 'Surrogate primary key for customer.';
COMMENT ON COLUMN core.customers.full_name IS 'Customer full name.';
COMMENT ON COLUMN core.customers.phone IS 'Unique primary mobile number.';
COMMENT ON COLUMN core.customers.email IS 'Optional unique email address.';
COMMENT ON COLUMN core.customers.created_at IS 'Account registration timestamp.';

CREATE TABLE core.addresses (
  address_id           INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id          INT NOT NULL REFERENCES core.customers(customer_id),
  nearest_warehouse_id INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  label                VARCHAR(30) NOT NULL DEFAULT 'HOME',
  street_line          VARCHAR(255) NOT NULL,
  locality             VARCHAR(100) NOT NULL,
  pincode              VARCHAR(10) NOT NULL,
  latitude             NUMERIC(9,6),
  longitude            NUMERIC(9,6),
  is_default           BOOLEAN NOT NULL DEFAULT FALSE
);

COMMENT ON TABLE core.addresses IS 'Saved customer delivery addresses mapped to their serving dark store.';
COMMENT ON COLUMN core.addresses.address_id IS 'Surrogate primary key for delivery address.';
COMMENT ON COLUMN core.addresses.customer_id IS 'Owning customer ID.';
COMMENT ON COLUMN core.addresses.nearest_warehouse_id IS 'Dark store assigned to serve this address within 2-3 km.';
COMMENT ON COLUMN core.addresses.label IS 'Address tag such as HOME, WORK, OTHER.';
COMMENT ON COLUMN core.addresses.street_line IS 'Building, flat, and street details.';
COMMENT ON COLUMN core.addresses.locality IS 'Neighborhood or area name.';
COMMENT ON COLUMN core.addresses.pincode IS 'Postal PIN code.';
COMMENT ON COLUMN core.addresses.latitude IS 'WGS84 latitude coordinate.';
COMMENT ON COLUMN core.addresses.longitude IS 'WGS84 longitude coordinate.';
COMMENT ON COLUMN core.addresses.is_default IS 'Whether this is the customer default address.';

CREATE TABLE core.orders (
  order_id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_number        VARCHAR(40) NOT NULL CONSTRAINT uq_orders_number UNIQUE,
  customer_id         INT NOT NULL REFERENCES core.customers(customer_id),
  address_id          INT NOT NULL REFERENCES core.addresses(address_id),
  warehouse_id        INT NOT NULL REFERENCES core.warehouses(warehouse_id),
  picker_id           INT REFERENCES core.employees(employee_id),
  rider_id            INT REFERENCES core.delivery_riders(rider_id),
  status              VARCHAR(25) NOT NULL DEFAULT 'PLACED'
                        CONSTRAINT chk_orders_status CHECK (status IN ('PLACED', 'PACKED', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CANCELLED')),
  cancellation_reason VARCHAR(40),
  total_amount        core.money_inr NOT NULL DEFAULT 0.00,
  placed_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  delivered_at        TIMESTAMPTZ,
  CONSTRAINT chk_orders_delivered_after_placed CHECK (delivered_at IS NULL OR delivered_at >= placed_at)
);

COMMENT ON TABLE core.orders IS 'Customer quick-commerce orders fulfilled from a dark store.';
COMMENT ON COLUMN core.orders.order_id IS 'Surrogate primary key for customer order.';
COMMENT ON COLUMN core.orders.order_number IS 'Unique customer-facing order code.';
COMMENT ON COLUMN core.orders.customer_id IS 'Customer who placed the order.';
COMMENT ON COLUMN core.orders.address_id IS 'Delivery address selected at checkout.';
COMMENT ON COLUMN core.orders.warehouse_id IS 'Fulfilling dark store ID.';
COMMENT ON COLUMN core.orders.picker_id IS 'Dark store picker assigned to collect items.';
COMMENT ON COLUMN core.orders.rider_id IS 'Delivery rider assigned for last-mile drop.';
COMMENT ON COLUMN core.orders.status IS 'Order lifecycle state: PLACED -> PACKED -> OUT_FOR_DELIVERY -> DELIVERED or CANCELLED.';
COMMENT ON COLUMN core.orders.cancellation_reason IS 'Reason when status is CANCELLED (e.g., OUT_OF_STOCK, CUSTOMER_CANCELLED).';
COMMENT ON COLUMN core.orders.total_amount IS 'Order grand total in INR.';
COMMENT ON COLUMN core.orders.placed_at IS 'Timestamp when order was placed.';
COMMENT ON COLUMN core.orders.delivered_at IS 'Timestamp when order was delivered to customer.';

CREATE TABLE core.order_items (
  order_item_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id      BIGINT NOT NULL REFERENCES core.orders(order_id),
  product_id    INT NOT NULL REFERENCES core.products(product_id),
  batch_id      INT NOT NULL,
  quantity      INT NOT NULL CHECK (quantity > 0),
  unit_price    core.money_inr NOT NULL CHECK (unit_price > 0),
  unit_mrp      core.money_inr NOT NULL CHECK (unit_mrp > 0),
  CONSTRAINT fk_order_items_batch_product
    FOREIGN KEY (batch_id, product_id) REFERENCES core.batches(batch_id, product_id),
  CONSTRAINT chk_order_items_price_le_mrp CHECK (unit_price <= unit_mrp)
);

COMMENT ON TABLE core.order_items IS 'Batch-allocated order line items with price and MRP snapshotted at checkout.';
COMMENT ON COLUMN core.order_items.order_item_id IS 'Surrogate primary key for order line item.';
COMMENT ON COLUMN core.order_items.order_id IS 'Parent customer order ID.';
COMMENT ON COLUMN core.order_items.product_id IS 'Purchased SKU.';
COMMENT ON COLUMN core.order_items.batch_id IS 'Specific batch allocated by FEFO.';
COMMENT ON COLUMN core.order_items.quantity IS 'Units purchased.';
COMMENT ON COLUMN core.order_items.unit_price IS 'Snapshotted selling price per unit; must not exceed unit_mrp.';
COMMENT ON COLUMN core.order_items.unit_mrp IS 'Snapshotted MRP per unit at time of purchase.';

CREATE TABLE core.payments (
  payment_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id       BIGINT NOT NULL REFERENCES core.orders(order_id),
  payment_method VARCHAR(20) NOT NULL
                   CONSTRAINT chk_payments_method CHECK (payment_method IN ('UPI', 'CARD', 'COD', 'WALLET')),
  payment_status VARCHAR(20) NOT NULL
                   CONSTRAINT chk_payments_status CHECK (payment_status IN ('PENDING', 'CAPTURED', 'FAILED', 'REFUNDED')),
  amount         core.money_inr NOT NULL CHECK (amount > 0),
  gateway_txn_id VARCHAR(80) CONSTRAINT uq_payments_gateway_txn UNIQUE,
  paid_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.payments IS 'Payment attempts and settlements linked to customer orders.';
COMMENT ON COLUMN core.payments.payment_id IS 'Surrogate primary key for payment transaction.';
COMMENT ON COLUMN core.payments.order_id IS 'Associated customer order ID.';
COMMENT ON COLUMN core.payments.payment_method IS 'Payment instrument used (UPI, CARD, COD, WALLET).';
COMMENT ON COLUMN core.payments.payment_status IS 'Settlement status.';
COMMENT ON COLUMN core.payments.amount IS 'Payment amount in INR.';
COMMENT ON COLUMN core.payments.gateway_txn_id IS 'Unique external gateway transaction ID (NULL for COD pending).';
COMMENT ON COLUMN core.payments.paid_at IS 'Timestamp of payment event.';

CREATE TABLE core.returns (
  return_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  return_number VARCHAR(40) NOT NULL CONSTRAINT uq_returns_number UNIQUE,
  order_id      BIGINT NOT NULL REFERENCES core.orders(order_id),
  status        VARCHAR(20) NOT NULL DEFAULT 'REQUESTED'
                  CONSTRAINT chk_returns_status CHECK (status IN ('REQUESTED', 'APPROVED', 'REJECTED', 'REFUNDED')),
  requested_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  processed_at  TIMESTAMPTZ
);

COMMENT ON TABLE core.returns IS 'Customer return requests tied to delivered orders.';
COMMENT ON COLUMN core.returns.return_id IS 'Surrogate primary key for return header.';
COMMENT ON COLUMN core.returns.return_number IS 'Unique return ticket number.';
COMMENT ON COLUMN core.returns.order_id IS 'Original order being returned.';
COMMENT ON COLUMN core.returns.status IS 'Return approval and refund status.';
COMMENT ON COLUMN core.returns.requested_at IS 'Timestamp when customer initiated return.';
COMMENT ON COLUMN core.returns.processed_at IS 'Timestamp when return was approved/rejected/refunded.';

CREATE TABLE core.return_items (
  return_item_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  return_id      BIGINT NOT NULL REFERENCES core.returns(return_id),
  order_item_id  BIGINT NOT NULL REFERENCES core.order_items(order_item_id),
  quantity       INT NOT NULL CHECK (quantity > 0),
  reason         VARCHAR(100) NOT NULL,
  refund_amount  core.money_inr NOT NULL
);

COMMENT ON TABLE core.return_items IS 'Line-level returned quantities and refund amounts for partial or full returns.';
COMMENT ON COLUMN core.return_items.return_item_id IS 'Surrogate primary key for return line item.';
COMMENT ON COLUMN core.return_items.return_id IS 'Parent return request ID.';
COMMENT ON COLUMN core.return_items.order_item_id IS 'Original order line item returned.';
COMMENT ON COLUMN core.return_items.quantity IS 'Units returned.';
COMMENT ON COLUMN core.return_items.reason IS 'Customer return reason.';
COMMENT ON COLUMN core.return_items.refund_amount IS 'INR amount refunded for this line.';
