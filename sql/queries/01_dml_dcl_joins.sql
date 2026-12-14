-- =============================================================================
-- Day 6 Query Library: DML, DCL, Joins, Set Operations & Subqueries (Q01 - Q25)
-- Note: DML/DCL demo blocks (Q01-Q04) execute inside BEGIN ... ROLLBACK so
--       re-running this file leaves the seeded dataset untouched.
-- =============================================================================

-- Q01 | Difficulty: Easy | Topic: INSERT ... RETURNING
-- Business question: How do we add a new product SKU and immediately capture its generated product_id?
BEGIN;
WITH new_prod AS (
  INSERT INTO core.products (sku, name, category_id, brand_id, unit_of_measure, reorder_level)
  SELECT
    'NX-DEMO-9001',
    'Amul Demo Gold Milk 1L',
    c.category_id,
    b.brand_id,
    '1L',
    40
  FROM core.categories c
  JOIN core.brands b ON b.name = 'Amul'
  WHERE c.is_leaf = TRUE
  ORDER BY c.category_id
  LIMIT 1
  RETURNING product_id, sku, name
)
INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
SELECT product_id, 68.00, 72.00, now(), NULL, TRUE
FROM new_prod
RETURNING product_id, selling_price, mrp;
ROLLBACK;

-- Q02 | Difficulty: Easy | Topic: UPDATE ... RETURNING
-- Business question: How do we apply a 5% promotional discount while keeping selling_price <= mrp?
BEGIN;
UPDATE core.product_prices
SET selling_price = ROUND((selling_price * 0.95)::numeric, 2)
WHERE product_id BETWEEN 1 AND 5
  AND valid_to IS NULL
  AND ROUND((selling_price * 0.95)::numeric, 2) <= mrp
RETURNING product_id, mrp, selling_price;
ROLLBACK;

-- Q03 | Difficulty: Medium | Topic: INSERT ... SELECT (SCD Type 2 Price Revision)
-- Business question: How do we close an active price version and insert the new historical price row?
BEGIN;
WITH closed_price AS (
  UPDATE core.product_prices
  SET valid_to   = now(),
      is_current = FALSE
  WHERE product_id = 1
    AND is_current = TRUE
  RETURNING product_id, mrp, valid_to
)
INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
SELECT product_id, LEAST(mrp, 29.00), mrp, valid_to, NULL, TRUE
FROM closed_price
RETURNING price_id, product_id, selling_price, valid_from, is_current;
ROLLBACK;

-- Q04 | Difficulty: Easy | Topic: DELETE ... RETURNING
-- Business question: How do we archive/delete resolved reorder alerts older than 90 days?
BEGIN;
DELETE FROM core.reorder_alerts
WHERE status = 'RESOLVED'
  AND resolved_at < now() - INTERVAL '90 days'
RETURNING alert_id, warehouse_id, product_id, resolved_at;
ROLLBACK;

-- Q05 | Difficulty: Easy | Topic: Multi-table INNER JOIN (Business Q1)
-- Business question: What is the current total stock of each product in each dark store?
SELECT
  w.warehouse_code,
  w.name AS store_name,
  p.sku,
  p.name AS product_name,
  b.name AS brand_name,
  SUM(sl.quantity) AS total_on_hand,
  SUM(sl.quantity - sl.reserved_quantity) AS available_qty
FROM core.stock_levels sl
INNER JOIN core.warehouses w ON w.warehouse_id = sl.warehouse_id
INNER JOIN core.products p   ON p.product_id   = sl.product_id
INNER JOIN core.brands b     ON b.brand_id     = p.brand_id
WHERE w.warehouse_type = 'DARK_STORE'
GROUP BY w.warehouse_code, w.name, p.sku, p.name, b.name
ORDER BY w.warehouse_code, total_on_hand DESC
LIMIT 50;

-- Q06 | Difficulty: Medium | Topic: LEFT JOIN across 4 tables (Business Q2)
-- Business question: Which products are currently below their reorder level in each dark store?
SELECT
  w.warehouse_code,
  w.city,
  p.sku,
  p.name AS product_name,
  c.name AS category_name,
  COALESCE(SUM(sl.quantity), 0) AS current_stock,
  p.reorder_level
FROM core.warehouses w
CROSS JOIN core.products p
INNER JOIN core.categories c ON c.category_id = p.category_id
LEFT JOIN core.stock_levels sl
  ON sl.warehouse_id = w.warehouse_id
 AND sl.product_id   = p.product_id
WHERE w.warehouse_type = 'DARK_STORE'
GROUP BY w.warehouse_code, w.city, p.sku, p.name, c.name, p.reorder_level
HAVING COALESCE(SUM(sl.quantity), 0) < p.reorder_level
ORDER BY current_stock ASC, w.warehouse_code
LIMIT 50;

-- Q07 | Difficulty: Medium | Topic: INNER JOIN with date filter (Business Q3)
-- Business question: Which stocked batches expire within the next 7 days of year-end (2026-12-28 to 2027-01-05)?
SELECT
  w.warehouse_code,
  p.sku,
  p.name AS product_name,
  bt.batch_code,
  bt.expiry_date,
  sl.quantity AS units_at_risk,
  (sl.quantity * bt.unit_cost) AS cost_value_at_risk
FROM core.stock_levels sl
INNER JOIN core.batches bt   ON bt.batch_id    = sl.batch_id
INNER JOIN core.products p   ON p.product_id   = sl.product_id
INNER JOIN core.warehouses w ON w.warehouse_id = sl.warehouse_id
WHERE sl.quantity > 0
  AND bt.expiry_date BETWEEN DATE '2026-12-28' AND DATE '2027-01-05'
ORDER BY bt.expiry_date ASC, cost_value_at_risk DESC
LIMIT 50;

-- Q08 | Difficulty: Medium | Topic: 4-table JOIN (Orders -> Customers -> Warehouses -> Riders)
-- Business question: Which recent delivered orders were fulfilled in each city, including rider details?
SELECT
  o.order_number,
  o.placed_at,
  o.delivered_at,
  EXTRACT(EPOCH FROM (o.delivered_at - o.placed_at)) / 60.0 AS delivery_minutes,
  w.city,
  w.warehouse_code,
  cu.full_name AS customer_name,
  dr.full_name AS rider_name,
  o.total_amount
FROM core.orders o
INNER JOIN core.warehouses w       ON w.warehouse_id = o.warehouse_id
INNER JOIN core.customers cu       ON cu.customer_id = o.customer_id
LEFT JOIN core.delivery_riders dr  ON dr.rider_id    = o.rider_id
WHERE o.status = 'DELIVERED'
ORDER BY o.placed_at DESC
LIMIT 30;

-- Q09 | Difficulty: Medium | Topic: LEFT JOIN for Supplier Rejection & PO Fill Visibility
-- Business question: Which purchase order lines had dock rejections at GRN inspection?
SELECT
  po.po_number,
  s.name AS supplier_name,
  g.grn_number,
  p.sku,
  p.name AS product_name,
  gi.received_qty,
  gi.rejected_qty
FROM core.grn_items gi
INNER JOIN core.grns g                  ON g.grn_id     = gi.grn_id
INNER JOIN core.purchase_order_items pi ON pi.po_item_id = gi.po_item_id
INNER JOIN core.purchase_orders po      ON po.po_id     = g.po_id
INNER JOIN core.suppliers s             ON s.supplier_id = po.supplier_id
INNER JOIN core.products p              ON p.product_id = pi.product_id
WHERE gi.rejected_qty > 0
ORDER BY gi.rejected_qty DESC
LIMIT 30;

-- Q10 | Difficulty: Easy | Topic: SELF JOIN
-- Business question: What are all parent-child category pairs in the 3-level catalogue hierarchy?
SELECT
  parent.category_id AS parent_id,
  parent.name        AS parent_category,
  child.category_id  AS child_id,
  child.name         AS child_category,
  child.is_leaf
FROM core.categories child
INNER JOIN core.categories parent
  ON parent.category_id = child.parent_category_id
ORDER BY parent.name, child.name;

-- Q11 | Difficulty: Medium | Topic: CROSS JOIN (Coverage Matrix)
-- Business question: For the top 5 Mumbai dark stores and top 5 SKUs, which combinations currently have zero stock?
WITH top_skus AS (
  SELECT product_id, sku, name
  FROM core.products
  ORDER BY product_id
  LIMIT 5
)
SELECT
  w.warehouse_code,
  t.sku,
  t.name AS product_name,
  COALESCE(SUM(sl.quantity), 0) AS qty_on_hand
FROM core.warehouses w
CROSS JOIN top_skus t
LEFT JOIN core.stock_levels sl
  ON sl.warehouse_id = w.warehouse_id
 AND sl.product_id   = t.product_id
WHERE w.city = 'Mumbai'
  AND w.warehouse_type = 'DARK_STORE'
GROUP BY w.warehouse_code, t.sku, t.name
ORDER BY w.warehouse_code, t.sku;

-- Q12 | Difficulty: Medium | Topic: FULL OUTER JOIN
-- Business question: Compare active primary supplier contracts vs actual GRN deliveries per supplier-product pair.
WITH contracted AS (
  SELECT DISTINCT supplier_id, product_id, contract_cost
  FROM core.supplier_products
  WHERE is_current = TRUE
),
delivered AS (
  SELECT DISTINCT po.supplier_id, pi.product_id
  FROM core.purchase_orders po
  INNER JOIN core.purchase_order_items pi ON pi.po_id = po.po_id
  WHERE po.status IN ('PARTIALLY_RECEIVED', 'RECEIVED')
)
SELECT
  COALESCE(c.supplier_id, d.supplier_id) AS supplier_id,
  COALESCE(c.product_id, d.product_id)   AS product_id,
  c.contract_cost,
  (c.supplier_id IS NOT NULL) AS has_active_contract,
  (d.supplier_id IS NOT NULL) AS has_delivery_history
FROM contracted c
FULL OUTER JOIN delivered d
  ON d.supplier_id = c.supplier_id
 AND d.product_id  = c.product_id
WHERE c.supplier_id IS NULL OR d.supplier_id IS NULL
LIMIT 40;

-- Q13 | Difficulty: Medium | Topic: EXCEPT (Set Difference)
-- Business question: Which products were sold in Mumbai dark stores but never sold in Delhi dark stores?
SELECT p.product_id, p.sku, p.name
FROM core.order_items oi
INNER JOIN core.orders o     ON o.order_id     = oi.order_id
INNER JOIN core.warehouses w ON w.warehouse_id = o.warehouse_id
INNER JOIN core.products p   ON p.product_id   = oi.product_id
WHERE w.city = 'Mumbai' AND o.status <> 'CANCELLED'
EXCEPT
SELECT p.product_id, p.sku, p.name
FROM core.order_items oi
INNER JOIN core.orders o     ON o.order_id     = oi.order_id
INNER JOIN core.warehouses w ON w.warehouse_id = o.warehouse_id
INNER JOIN core.products p   ON p.product_id   = oi.product_id
WHERE w.city = 'Delhi' AND o.status <> 'CANCELLED'
ORDER BY product_id
LIMIT 50;

-- Q14 | Difficulty: Medium | Topic: INTERSECT
-- Business question: Which products were both sold to customers AND written off as wastage in Q4 2026?
SELECT oi.product_id
FROM core.order_items oi
INNER JOIN core.orders o ON o.order_id = oi.order_id
WHERE o.placed_at >= TIMESTAMPTZ '2026-10-01 00:00:00+00'
INTERSECT
SELECT wr.product_id
FROM core.wastage_records wr
WHERE wr.recorded_at >= TIMESTAMPTZ '2026-10-01 00:00:00+00'
ORDER BY product_id
LIMIT 50;

-- Q15 | Difficulty: Easy | Topic: UNION ALL
-- Business question: Produce a unified timeline of inbound GRNs and outbound stock transfers for Central Warehouse.
SELECT
  'GRN_RECEIPT' AS event_kind,
  g.grn_number  AS doc_number,
  g.received_at AS event_time
FROM core.grns g
INNER JOIN core.warehouses w ON w.warehouse_id = g.warehouse_id
WHERE w.warehouse_type = 'CENTRAL'
UNION ALL
SELECT
  'STORE_TRANSFER' AS event_kind,
  st.transfer_number AS doc_number,
  st.shipped_at      AS event_time
FROM core.stock_transfers st
INNER JOIN core.warehouses w ON w.warehouse_id = st.from_warehouse_id
WHERE w.warehouse_type = 'CENTRAL'
ORDER BY event_time DESC
LIMIT 40;

-- Q16 | Difficulty: Medium | Topic: Subquery in WHERE (Scalar/Aggregate)
-- Business question: Which products have a current selling price above the overall catalogue average?
SELECT
  p.product_id,
  p.sku,
  p.name,
  pp.selling_price,
  pp.mrp
FROM core.products p
INNER JOIN core.product_prices pp ON pp.product_id = p.product_id AND pp.valid_to IS NULL
WHERE pp.selling_price > (
  SELECT AVG(selling_price) FROM core.product_prices WHERE valid_to IS NULL
)
ORDER BY pp.selling_price DESC
LIMIT 30;

-- Q17 | Difficulty: Medium | Topic: Subquery in FROM (Derived Table)
-- Business question: Which products are priced higher than their own leaf category average selling price?
SELECT
  p.sku,
  p.name AS product_name,
  c.name AS category_name,
  pp.selling_price,
  ROUND(cat_avg.avg_price, 2) AS category_avg_price
FROM core.products p
INNER JOIN core.categories c      ON c.category_id  = p.category_id
INNER JOIN core.product_prices pp ON pp.product_id  = p.product_id AND pp.valid_to IS NULL
INNER JOIN (
  SELECT p2.category_id, AVG(pp2.selling_price) AS avg_price
  FROM core.products p2
  INNER JOIN core.product_prices pp2 ON pp2.product_id = p2.product_id AND pp2.valid_to IS NULL
  GROUP BY p2.category_id
) cat_avg ON cat_avg.category_id = p.category_id
WHERE pp.selling_price > cat_avg.avg_price
ORDER BY (pp.selling_price - cat_avg.avg_price) DESC
LIMIT 40;

-- Q18 | Difficulty: Medium | Topic: Subquery in SELECT (Business Q18 point-in-time lookup)
-- Business question: What was each top product's active selling price on 2026-05-15 alongside its current price?
SELECT
  p.product_id,
  p.sku,
  p.name,
  cur_pp.selling_price AS current_price,
  (
    SELECT pp.selling_price
    FROM core.product_prices pp
    WHERE pp.product_id = p.product_id
      AND pp.valid_from <= TIMESTAMPTZ '2026-05-15 12:00:00+00'
      AND (pp.valid_to IS NULL OR pp.valid_to > TIMESTAMPTZ '2026-05-15 12:00:00+00')
    LIMIT 1
  ) AS price_on_2026_05_15
FROM core.products p
INNER JOIN core.product_prices cur_pp ON cur_pp.product_id = p.product_id AND cur_pp.valid_to IS NULL
ORDER BY p.product_id
LIMIT 30;

-- Q19 | Difficulty: Medium | Topic: Subquery with IN (Business Q17)
-- Business question: How many orders were cancelled due to OUT_OF_STOCK across each city?
SELECT
  w.city,
  COUNT(o.order_id) AS out_of_stock_cancellations
FROM core.orders o
INNER JOIN core.warehouses w ON w.warehouse_id = o.warehouse_id
WHERE o.status = 'CANCELLED'
  AND o.cancellation_reason = 'OUT_OF_STOCK'
  AND o.warehouse_id IN (
    SELECT warehouse_id FROM core.warehouses WHERE warehouse_type = 'DARK_STORE'
  )
GROUP BY w.city
ORDER BY out_of_stock_cancellations DESC;

-- Q20 | Difficulty: Medium | Topic: Correlated Subquery (Latest Batch)
-- Business question: What is the latest-expiring batch registered for each product?
SELECT
  p.product_id,
  p.sku,
  p.name,
  b.batch_code,
  b.mfg_date,
  b.expiry_date
FROM core.products p
INNER JOIN core.batches b ON b.product_id = p.product_id
WHERE b.batch_id = (
  SELECT b2.batch_id
  FROM core.batches b2
  WHERE b2.product_id = p.product_id
  ORDER BY b2.expiry_date DESC, b2.batch_id DESC
  LIMIT 1
)
ORDER BY p.product_id
LIMIT 40;

-- Q21 | Difficulty: Medium | Topic: Correlated Subquery (Latest Customer Order)
-- Business question: What was the most recent order date and amount for the first 30 customers?
SELECT
  c.customer_id,
  c.full_name,
  (
    SELECT MAX(o.placed_at)
    FROM core.orders o
    WHERE o.customer_id = c.customer_id
  ) AS last_order_at,
  (
    SELECT o2.total_amount
    FROM core.orders o2
    WHERE o2.customer_id = c.customer_id
    ORDER BY o2.placed_at DESC, o2.order_id DESC
    LIMIT 1
  ) AS last_order_amount
FROM core.customers c
ORDER BY c.customer_id
LIMIT 30;

-- Q22 | Difficulty: Hard | Topic: Correlated Subquery (Store Stock vs Product Average)
-- Business question: Which dark store stock records hold above-average quantity compared to all stores carrying that SKU?
SELECT
  sl.warehouse_id,
  sl.product_id,
  SUM(sl.quantity) AS store_qty
FROM core.stock_levels sl
GROUP BY sl.warehouse_id, sl.product_id
HAVING SUM(sl.quantity) > (
  SELECT AVG(store_totals.qty)
  FROM (
    SELECT SUM(sl2.quantity) AS qty
    FROM core.stock_levels sl2
    WHERE sl2.product_id = sl.product_id
    GROUP BY sl2.warehouse_id
  ) store_totals
)
ORDER BY store_qty DESC
LIMIT 30;

-- Q23 | Difficulty: Medium | Topic: EXISTS + NOT EXISTS Anti-Join (Business Q9)
-- Business question: Which customers placed their first order but never placed a second order?
SELECT
  c.customer_id,
  c.full_name,
  c.phone,
  first_o.order_number AS first_order_number,
  first_o.placed_at    AS first_order_at
FROM core.customers c
INNER JOIN core.orders first_o
  ON first_o.customer_id = c.customer_id
WHERE NOT EXISTS (
  SELECT 1
  FROM core.orders other_o
  WHERE other_o.customer_id = c.customer_id
    AND other_o.order_id <> first_o.order_id
)
ORDER BY first_o.placed_at DESC
LIMIT 50;

-- Q24 | Difficulty: Medium | Topic: NOT EXISTS Anti-Join (Business Q5)
-- Business question: Which products are dead stock (zero sales in the last 30 days of 2026: Dec 2 - Dec 31)?
SELECT
  p.product_id,
  p.sku,
  p.name,
  pp.selling_price
FROM core.products p
LEFT JOIN core.product_prices pp ON pp.product_id = p.product_id AND pp.valid_to IS NULL
WHERE NOT EXISTS (
  SELECT 1
  FROM core.order_items oi
  INNER JOIN core.orders o ON o.order_id = oi.order_id
  WHERE oi.product_id = p.product_id
    AND o.status <> 'CANCELLED'
    AND o.placed_at >= TIMESTAMPTZ '2026-12-01 00:00:00+00'
)
ORDER BY p.product_id
LIMIT 50;

-- Q25 | Difficulty: Easy | Topic: DCL (GRANT / REVOKE)
-- Business question: How do we provision a read-only analyst role (analyst_demo) scoped strictly to core SELECT?
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'analyst_demo') THEN
    CREATE ROLE analyst_demo NOLOGIN;
  END IF;
END $$;

REVOKE ALL ON SCHEMA core FROM analyst_demo;
REVOKE ALL ON ALL TABLES IN SCHEMA core FROM analyst_demo;
GRANT USAGE ON SCHEMA core TO analyst_demo;
GRANT SELECT ON ALL TABLES IN SCHEMA core TO analyst_demo;
