SELECT order_id, order_number, status, placed_at
FROM core.orders
WHERE warehouse_id = 3
  AND status IN ('PLACED', 'PACKED')
ORDER BY placed_at ASC
LIMIT 25;
