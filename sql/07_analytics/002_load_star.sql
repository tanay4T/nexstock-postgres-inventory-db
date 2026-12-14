-- 002_load_star.sql
-- Day 25: Idempotent star-schema load procedure + pre-aggregated star MV for OLTP vs Star vs MV benchmarking.

CREATE OR REPLACE PROCEDURE analytics.load_star_schema(p_full_rebuild BOOLEAN DEFAULT FALSE)
LANGUAGE plpgsql
AS $$
DECLARE
  v_since TIMESTAMPTZ := TIMESTAMPTZ '1970-01-01 00:00:00+00';
  v_max_ts TIMESTAMPTZ;
BEGIN
  -- 1. Dimensions (idempotent upsert on business key)
  WITH RECURSIVE cat_paths AS (
    SELECT category_id, name::text AS l1, NULL::text AS l2, NULL::text AS l3, 1 AS depth
    FROM core.categories WHERE parent_category_id IS NULL
    UNION ALL
    SELECT c.category_id,
           cp.l1,
           CASE WHEN cp.depth = 1 THEN c.name ELSE cp.l2 END,
           CASE WHEN cp.depth = 2 THEN c.name ELSE cp.l3 END,
           cp.depth + 1
    FROM core.categories c
    INNER JOIN cat_paths cp ON cp.category_id = c.parent_category_id
  )
  INSERT INTO analytics.dim_product (product_id, sku, name, brand_name, category_l1, category_l2, category_l3, is_active)
  SELECT
    p.product_id,
    p.sku,
    p.name,
    b.name,
    COALESCE(cp.l1, 'Unknown'),
    COALESCE(cp.l2, 'Unknown'),
    COALESCE(cp.l3, 'Unknown'),
    p.is_active
  FROM core.products p
  INNER JOIN core.brands b ON b.brand_id = p.brand_id
  LEFT JOIN cat_paths cp   ON cp.category_id = p.category_id
  ON CONFLICT (product_id) DO UPDATE
    SET sku         = EXCLUDED.sku,
        name        = EXCLUDED.name,
        brand_name  = EXCLUDED.brand_name,
        category_l1 = EXCLUDED.category_l1,
        category_l2 = EXCLUDED.category_l2,
        category_l3 = EXCLUDED.category_l3,
        is_active   = EXCLUDED.is_active;

  INSERT INTO analytics.dim_warehouse (warehouse_id, warehouse_code, warehouse_name, warehouse_type, city)
  SELECT warehouse_id, warehouse_code, name, warehouse_type, city
  FROM core.warehouses
  ON CONFLICT (warehouse_id) DO UPDATE
    SET warehouse_code = EXCLUDED.warehouse_code,
        warehouse_name = EXCLUDED.warehouse_name,
        warehouse_type = EXCLUDED.warehouse_type,
        city           = EXCLUDED.city;

  WITH first_ord AS (
    SELECT customer_id, MIN(placed_at) AS first_placed
    FROM core.orders
    WHERE status <> 'CANCELLED'
    GROUP BY customer_id
  )
  INSERT INTO analytics.dim_customer (customer_id, city, signup_date_key, first_order_date_key)
  SELECT
    c.customer_id,
    COALESCE(c.city, 'Unknown'),
    COALESCE(to_char(c.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD')::INT, -1),
    COALESCE(to_char(fo.first_placed AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD')::INT, -1)
  FROM core.customers c
  LEFT JOIN first_ord fo ON fo.customer_id = c.customer_id
  ON CONFLICT (customer_id) DO UPDATE
    SET city                 = EXCLUDED.city,
        first_order_date_key = EXCLUDED.first_order_date_key;

  INSERT INTO analytics.dim_supplier (supplier_id, supplier_code, name, city, payment_terms_days, is_active)
  SELECT supplier_id, supplier_code, name, COALESCE(city, 'Unknown'), payment_terms_days, is_active
  FROM core.suppliers
  ON CONFLICT (supplier_id) DO UPDATE
    SET supplier_code      = EXCLUDED.supplier_code,
        name               = EXCLUDED.name,
        city               = EXCLUDED.city,
        payment_terms_days = EXCLUDED.payment_terms_days,
        is_active          = EXCLUDED.is_active;

  -- 2. Transaction Fact: fact_sales (trailing 7-day watermark or full rebuild)
  IF NOT p_full_rebuild THEN
    SELECT COALESCE(loaded_through - INTERVAL '7 days', v_since)
    INTO v_since
    FROM analytics.etl_watermark
    WHERE fact_name = 'fact_sales';
  END IF;

  INSERT INTO analytics.fact_sales (
    order_item_id, order_id, date_key, product_key, warehouse_key, customer_key,
    quantity, unit_price, revenue, cost
  )
  SELECT
    oi.order_item_id,
    oi.order_id,
    COALESCE(to_char(o.placed_at AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD')::INT, -1),
    COALESCE(dp.product_key, -1),
    COALESCE(dw.warehouse_key, -1),
    COALESCE(dc.customer_key, -1),
    oi.quantity,
    oi.unit_price,
    (oi.quantity * oi.unit_price)::NUMERIC(14,2),
    (oi.quantity * bt.unit_cost)::NUMERIC(14,2)
  FROM core.order_items oi
  INNER JOIN core.orders o          ON o.order_id     = oi.order_id
  INNER JOIN core.batches bt        ON bt.batch_id    = oi.batch_id
  LEFT JOIN analytics.dim_product dp   ON dp.product_id   = oi.product_id
  LEFT JOIN analytics.dim_warehouse dw ON dw.warehouse_id = o.warehouse_id
  LEFT JOIN analytics.dim_customer dc  ON dc.customer_id  = o.customer_id
  WHERE o.status = 'DELIVERED'
    AND o.placed_at >= v_since
  ON CONFLICT (order_item_id) DO UPDATE
    SET date_key      = EXCLUDED.date_key,
        product_key   = EXCLUDED.product_key,
        warehouse_key = EXCLUDED.warehouse_key,
        customer_key  = EXCLUDED.customer_key,
        quantity      = EXCLUDED.quantity,
        unit_price    = EXCLUDED.unit_price,
        revenue       = EXCLUDED.revenue,
        cost          = EXCLUDED.cost;

  SELECT COALESCE(MAX(placed_at), now()) INTO v_max_ts
  FROM core.orders WHERE status = 'DELIVERED';

  INSERT INTO analytics.etl_watermark (fact_name, loaded_through)
  VALUES ('fact_sales', v_max_ts)
  ON CONFLICT (fact_name) DO UPDATE SET loaded_through = EXCLUDED.loaded_through;

  -- 3. Periodic Snapshot Fact: fact_inventory_snapshot (monthly closing stock, densified)
  WITH monthly AS (
    SELECT
      warehouse_id,
      product_id,
      date_trunc('month', moved_at AT TIME ZONE 'Asia/Kolkata')::DATE AS m,
      SUM(quantity)::INT AS net
    FROM core.stock_movements
    GROUP BY 1, 2, 3
  ),
  pairs AS (
    SELECT DISTINCT warehouse_id, product_id FROM monthly
  ),
  months AS (
    SELECT generate_series(DATE '2026-01-01', DATE '2026-12-01', INTERVAL '1 month')::DATE AS m
  ),
  densified AS (
    SELECT
      p.warehouse_id,
      p.product_id,
      (mo.m + INTERVAL '1 month' - INTERVAL '1 day')::DATE AS snapshot_date,
      SUM(COALESCE(mm.net, 0)) OVER (
        PARTITION BY p.warehouse_id, p.product_id
        ORDER BY mo.m
      )::INT AS closing_qty
    FROM pairs p
    CROSS JOIN months mo
    LEFT JOIN monthly mm
      ON mm.warehouse_id = p.warehouse_id
     AND mm.product_id   = p.product_id
     AND mm.m            = mo.m
  )
  INSERT INTO analytics.fact_inventory_snapshot (warehouse_key, product_key, date_key, closing_qty)
  SELECT
    COALESCE(dw.warehouse_key, -1),
    COALESCE(dp.product_key, -1),
    COALESCE(to_char(d.snapshot_date, 'YYYYMMDD')::INT, -1),
    d.closing_qty
  FROM densified d
  LEFT JOIN analytics.dim_warehouse dw ON dw.warehouse_id = d.warehouse_id
  LEFT JOIN analytics.dim_product dp   ON dp.product_id   = d.product_id
  ON CONFLICT (warehouse_key, product_key, date_key) DO UPDATE
    SET closing_qty = EXCLUDED.closing_qty;

  -- 4. Accumulating Snapshot Fact: fact_purchase_order_line
  WITH grn_dates AS (
    SELECT
      gi.po_item_id,
      MIN(g.received_at) AS first_recv,
      MAX(g.received_at) AS last_recv
    FROM core.grn_items gi
    INNER JOIN core.grns g ON g.grn_id = gi.grn_id
    GROUP BY gi.po_item_id
  )
  INSERT INTO analytics.fact_purchase_order_line (
    po_item_id, po_id, supplier_key, warehouse_key, product_key,
    created_date_key, expected_date_key, first_received_date_key, last_received_date_key,
    ordered_qty, received_qty, unit_cost, days_late
  )
  SELECT
    pi.po_item_id,
    pi.po_id,
    COALESCE(ds.supplier_key, -1),
    COALESCE(dw.warehouse_key, -1),
    COALESCE(dp.product_key, -1),
    COALESCE(to_char(po.ordered_at AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD')::INT, -1),
    COALESCE(to_char(po.expected_delivery_date, 'YYYYMMDD')::INT, -1),
    COALESCE(to_char(gd.first_recv AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD')::INT, -1),
    COALESCE(to_char(gd.last_recv  AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD')::INT, -1),
    pi.ordered_qty,
    pi.received_qty,
    pi.unit_cost,
    CASE WHEN gd.last_recv IS NOT NULL
         THEN GREATEST(0, (gd.last_recv AT TIME ZONE 'Asia/Kolkata')::DATE - po.expected_delivery_date)
    END
  FROM core.purchase_order_items pi
  INNER JOIN core.purchase_orders po ON po.po_id       = pi.po_id
  LEFT JOIN grn_dates gd             ON gd.po_item_id  = pi.po_item_id
  LEFT JOIN analytics.dim_supplier ds  ON ds.supplier_id  = po.supplier_id
  LEFT JOIN analytics.dim_warehouse dw ON dw.warehouse_id = po.warehouse_id
  LEFT JOIN analytics.dim_product dp   ON dp.product_id   = pi.product_id
  ON CONFLICT (po_item_id) DO UPDATE
    SET first_received_date_key = EXCLUDED.first_received_date_key,
        last_received_date_key  = EXCLUDED.last_received_date_key,
        received_qty            = EXCLUDED.received_qty,
        days_late               = EXCLUDED.days_late;
END;
$$;

CALL analytics.load_star_schema(TRUE);

CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.mv_star_monthly_cat_sales AS
SELECT
  d.year,
  d.month,
  p.category_l1,
  w.warehouse_name,
  SUM(f.revenue) AS revenue,
  SUM(f.cost)    AS cost,
  SUM(f.quantity) AS units_sold
FROM analytics.fact_sales f
INNER JOIN analytics.dim_date d      USING (date_key)
INNER JOIN analytics.dim_product p   USING (product_key)
INNER JOIN analytics.dim_warehouse w USING (warehouse_key)
GROUP BY d.year, d.month, p.category_l1, w.warehouse_name;

CREATE UNIQUE INDEX IF NOT EXISTS uidx_mv_star_monthly_cat
  ON analytics.mv_star_monthly_cat_sales (year, month, category_l1, warehouse_name);

REFRESH MATERIALIZED VIEW analytics.mv_star_monthly_cat_sales;
