SELECT p.product_id, p.sku, p.name
FROM core.products p
WHERE NOT EXISTS (
  SELECT 1
  FROM core.order_items oi
  INNER JOIN core.orders o ON o.order_id = oi.order_id
  WHERE oi.product_id = p.product_id
    AND o.placed_at >= TIMESTAMPTZ '2026-12-01 00:00:00+00'
)
ORDER BY p.product_id
LIMIT 50;
