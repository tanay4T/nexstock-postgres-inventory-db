WITH monthly_sku AS (
  SELECT
    o.warehouse_id,
    oi.product_id,
    SUM(oi.quantity * oi.unit_price) AS revenue
  FROM core.orders o
  INNER JOIN core.order_items oi ON oi.order_id = o.order_id
  WHERE o.warehouse_id = 3
    AND o.status <> 'CANCELLED'
    AND o.placed_at >= TIMESTAMPTZ '2026-11-01 00:00:00+00'
    AND o.placed_at <  TIMESTAMPTZ '2026-12-01 00:00:00+00'
  GROUP BY o.warehouse_id, oi.product_id
)
SELECT warehouse_id, product_id, revenue
FROM monthly_sku
ORDER BY revenue DESC
LIMIT 10;
