SELECT order_id, order_number, placed_at, total_amount
FROM core.orders
WHERE warehouse_id = 3
ORDER BY placed_at DESC, order_id DESC
OFFSET 5000 LIMIT 20;
