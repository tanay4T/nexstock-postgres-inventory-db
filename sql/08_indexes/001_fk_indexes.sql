-- 001_fk_indexes.sql
-- Day 17: Foreign-key indexes (P03, P04, P09).

CREATE INDEX IF NOT EXISTS idx_orders_customer
  ON core.orders (customer_id, placed_at DESC);

CREATE INDEX IF NOT EXISTS idx_order_items_order
  ON core.order_items (order_id);

CREATE INDEX IF NOT EXISTS idx_order_items_product
  ON core.order_items (product_id);
