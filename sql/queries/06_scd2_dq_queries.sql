-- =============================================================================
-- Day 22 Query Library: SCD Type 2 & Point-in-Time History (Q76 - Q80)
-- =============================================================================

-- Q76 | Difficulty: Easy | Topic: SCD Type 2 Point-in-Time Lookup (Business Q18)
-- Business question: What was product 42's selling price and MRP on 2026-06-01?
SELECT
  p.product_id,
  p.sku,
  p.name,
  pp.mrp,
  pp.selling_price,
  pp.valid_from,
  pp.valid_to
FROM core.product_prices pp
INNER JOIN core.products p ON p.product_id = pp.product_id
WHERE pp.product_id = 42
  AND pp.valid_from <= TIMESTAMPTZ '2026-06-01 00:00:00+00'
  AND (pp.valid_to IS NULL OR pp.valid_to > TIMESTAMPTZ '2026-06-01 00:00:00+00');

-- Q77 | Difficulty: Medium | Topic: SCD Type 2 Price Revision Trend (LAG)
-- Business question: Show price revisions per product with percentage change versus the prior version.
SELECT
  p.sku,
  p.name,
  pp.valid_from,
  pp.valid_to,
  pp.selling_price,
  LAG(pp.selling_price) OVER (PARTITION BY pp.product_id ORDER BY pp.valid_from) AS prev_price,
  ROUND(
    100.0 * (pp.selling_price - LAG(pp.selling_price) OVER (PARTITION BY pp.product_id ORDER BY pp.valid_from))
    / NULLIF(LAG(pp.selling_price) OVER (PARTITION BY pp.product_id ORDER BY pp.valid_from), 0),
    2
  ) AS pct_change
FROM core.product_prices pp
INNER JOIN core.products p ON p.product_id = pp.product_id
WHERE pp.product_id <= 20
ORDER BY p.product_id, pp.valid_from;

-- Q78 | Difficulty: Easy | Topic: SCD Type 2 Version Frequency
-- Business question: Which products have the most price versions recorded?
SELECT
  p.product_id,
  p.sku,
  p.name,
  COUNT(*) AS price_versions,
  MIN(pp.selling_price) AS min_price,
  MAX(pp.selling_price) AS max_price
FROM core.product_prices pp
INNER JOIN core.products p ON p.product_id = pp.product_id
GROUP BY p.product_id, p.sku, p.name
HAVING COUNT(*) > 1
ORDER BY price_versions DESC, p.product_id
LIMIT 25;

-- Q79 | Difficulty: Easy | Topic: SCD Type 2 Supplier History
-- Business question: List supplier payment terms and active-status history from core.supplier_history.
SELECT
  s.supplier_code,
  sh.name,
  sh.city,
  sh.payment_terms_days,
  sh.is_active,
  sh.valid_from,
  sh.valid_to
FROM core.supplier_history sh
INNER JOIN core.suppliers s ON s.supplier_id = sh.supplier_id
ORDER BY sh.supplier_id, sh.valid_from
LIMIT 50;

-- Q80 | Difficulty: Medium | Topic: As-Of Join (Supplier Version Active at PO Date)
-- Business question: For each recent purchase order, show the supplier's payment terms valid when the PO was ordered.
SELECT
  po.po_number,
  po.ordered_at,
  s.supplier_code,
  sh.name AS supplier_name_at_po_time,
  sh.payment_terms_days AS terms_at_po_time
FROM core.purchase_orders po
INNER JOIN core.suppliers s ON s.supplier_id = po.supplier_id
INNER JOIN core.supplier_history sh
  ON sh.supplier_id = po.supplier_id
 AND sh.valid_from <= po.ordered_at
 AND (sh.valid_to IS NULL OR sh.valid_to > po.ordered_at)
ORDER BY po.ordered_at DESC
LIMIT 30;
