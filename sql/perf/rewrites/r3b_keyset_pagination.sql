SELECT order_id, order_number, placed_at, total_amount
FROM core.orders
WHERE warehouse_id = 3
  AND (placed_at, order_id) < (TIMESTAMPTZ '2026-05-01 00:00:00+00', 50000)
ORDER BY placed_at DESC, order_id DESC
LIMIT 20;
