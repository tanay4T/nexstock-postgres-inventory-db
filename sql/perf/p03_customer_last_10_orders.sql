SELECT order_id, order_number, status, total_amount, placed_at
FROM core.orders
WHERE customer_id = 12345
ORDER BY placed_at DESC
LIMIT 10;
