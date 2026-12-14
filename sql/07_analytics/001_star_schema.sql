-- 001_star_schema.sql
-- Day 25: Dimensional star schema in analytics (5 dimensions with -1 Unknown members,
-- 3 fact table types: transaction, periodic snapshot, accumulating snapshot, and watermark table).

CREATE TABLE IF NOT EXISTS analytics.dim_date (
  date_key     INT PRIMARY KEY,
  full_date    DATE UNIQUE,
  year         INT,
  quarter      INT,
  month        INT,
  month_name   TEXT,
  week_of_year INT,
  day_of_month INT,
  day_of_week  INT,
  day_name     TEXT,
  is_weekend   BOOLEAN,
  fiscal_year  INT,
  is_festival  BOOLEAN NOT NULL DEFAULT FALSE
);

INSERT INTO analytics.dim_date
VALUES (-1, NULL, NULL, NULL, NULL, 'Unknown', NULL, NULL, NULL, 'Unknown', FALSE, NULL, FALSE)
ON CONFLICT (date_key) DO NOTHING;

INSERT INTO analytics.dim_date
SELECT
  to_char(d, 'YYYYMMDD')::INT,
  d::DATE,
  EXTRACT(YEAR FROM d)::INT,
  EXTRACT(QUARTER FROM d)::INT,
  EXTRACT(MONTH FROM d)::INT,
  to_char(d, 'Mon'),
  EXTRACT(WEEK FROM d)::INT,
  EXTRACT(DAY FROM d)::INT,
  EXTRACT(ISODOW FROM d)::INT,
  to_char(d, 'Dy'),
  EXTRACT(ISODOW FROM d) IN (6, 7),
  CASE WHEN EXTRACT(MONTH FROM d) >= 4 THEN EXTRACT(YEAR FROM d)::INT + 1
       ELSE EXTRACT(YEAR FROM d)::INT END,
  d::DATE IN (
    DATE '2026-01-26', DATE '2026-03-04', DATE '2026-08-15',
    DATE '2026-10-20', DATE '2026-11-08', DATE '2026-12-25'
  )
FROM generate_series(DATE '2025-01-01', DATE '2027-12-31', INTERVAL '1 day') d
ON CONFLICT (date_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS analytics.dim_product (
  product_key INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id  INT UNIQUE,
  sku         TEXT,
  name        TEXT,
  brand_name  TEXT,
  category_l1 TEXT,
  category_l2 TEXT,
  category_l3 TEXT,
  is_active   BOOLEAN
);

INSERT INTO analytics.dim_product (product_key, product_id, sku, name, brand_name, category_l1, category_l2, category_l3, is_active)
OVERRIDING SYSTEM VALUE
VALUES (-1, -1, 'UNKNOWN', 'Unknown Product', 'Unknown', 'Unknown', 'Unknown', 'Unknown', FALSE)
ON CONFLICT (product_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS analytics.dim_warehouse (
  warehouse_key  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  warehouse_id   INT UNIQUE,
  warehouse_code TEXT,
  warehouse_name TEXT,
  warehouse_type TEXT,
  city           TEXT
);

INSERT INTO analytics.dim_warehouse (warehouse_key, warehouse_id, warehouse_code, warehouse_name, warehouse_type, city)
OVERRIDING SYSTEM VALUE
VALUES (-1, -1, 'UNKNOWN', 'Unknown Warehouse', 'UNKNOWN', 'Unknown')
ON CONFLICT (warehouse_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS analytics.dim_customer (
  customer_key         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id          INT UNIQUE,
  city                 TEXT,
  signup_date_key      INT NOT NULL DEFAULT -1 REFERENCES analytics.dim_date(date_key),
  first_order_date_key INT NOT NULL DEFAULT -1 REFERENCES analytics.dim_date(date_key)
);

INSERT INTO analytics.dim_customer (customer_key, customer_id, city, signup_date_key, first_order_date_key)
OVERRIDING SYSTEM VALUE
VALUES (-1, -1, 'Unknown', -1, -1)
ON CONFLICT (customer_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS analytics.dim_supplier (
  supplier_key       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  supplier_id        INT UNIQUE,
  supplier_code      TEXT,
  name               TEXT,
  city               TEXT,
  payment_terms_days INT,
  is_active          BOOLEAN
);

INSERT INTO analytics.dim_supplier (supplier_key, supplier_id, supplier_code, name, city, payment_terms_days, is_active)
OVERRIDING SYSTEM VALUE
VALUES (-1, -1, 'UNKNOWN', 'Unknown Supplier', 'Unknown', 0, FALSE)
ON CONFLICT (supplier_key) DO NOTHING;

-- Fact 1: Transaction grain (one row per delivered order line item)
CREATE TABLE IF NOT EXISTS analytics.fact_sales (
  order_item_id BIGINT PRIMARY KEY,
  order_id      BIGINT NOT NULL,
  date_key      INT NOT NULL REFERENCES analytics.dim_date(date_key),
  product_key   INT NOT NULL REFERENCES analytics.dim_product(product_key),
  warehouse_key INT NOT NULL REFERENCES analytics.dim_warehouse(warehouse_key),
  customer_key  INT NOT NULL REFERENCES analytics.dim_customer(customer_key),
  quantity      INT NOT NULL,
  unit_price    NUMERIC(12,2) NOT NULL,
  revenue       NUMERIC(14,2) NOT NULL,
  cost          NUMERIC(14,2) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_fact_sales_date_wh_prod
  ON analytics.fact_sales (date_key, warehouse_key, product_key);

-- Fact 2: Periodic snapshot grain (one row per store, product, month-end)
CREATE TABLE IF NOT EXISTS analytics.fact_inventory_snapshot (
  warehouse_key INT NOT NULL REFERENCES analytics.dim_warehouse(warehouse_key),
  product_key   INT NOT NULL REFERENCES analytics.dim_product(product_key),
  date_key      INT NOT NULL REFERENCES analytics.dim_date(date_key),
  closing_qty   INT NOT NULL,
  PRIMARY KEY (warehouse_key, product_key, date_key)
);

-- Fact 3: Accumulating snapshot grain (one row per purchase order line)
CREATE TABLE IF NOT EXISTS analytics.fact_purchase_order_line (
  po_item_id             BIGINT PRIMARY KEY,
  po_id                  BIGINT NOT NULL,
  supplier_key           INT NOT NULL REFERENCES analytics.dim_supplier(supplier_key),
  warehouse_key          INT NOT NULL REFERENCES analytics.dim_warehouse(warehouse_key),
  product_key            INT NOT NULL REFERENCES analytics.dim_product(product_key),
  created_date_key       INT NOT NULL REFERENCES analytics.dim_date(date_key),
  expected_date_key      INT NOT NULL REFERENCES analytics.dim_date(date_key),
  first_received_date_key INT NOT NULL REFERENCES analytics.dim_date(date_key),
  last_received_date_key  INT NOT NULL REFERENCES analytics.dim_date(date_key),
  ordered_qty            INT NOT NULL,
  received_qty           INT NOT NULL,
  unit_cost              NUMERIC(12,2) NOT NULL,
  days_late              INT
);

CREATE TABLE IF NOT EXISTS analytics.etl_watermark (
  fact_name      TEXT PRIMARY KEY,
  loaded_through TIMESTAMPTZ NOT NULL
);
