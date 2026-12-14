\set cid random(1, 50000)
\set wid random(2, 21)
\set pid random_zipfian(1, 3000, 1.2)
SELECT warehouse_id, quantity FROM core.stock_levels WHERE product_id = :pid::int;
SELECT order_id, order_number, status, total_amount FROM core.orders WHERE customer_id = :cid::int ORDER BY placed_at DESC LIMIT 10;
SELECT order_id, placed_at FROM core.orders WHERE warehouse_id = :wid::int AND status IN ('PLACED', 'PACKED') ORDER BY placed_at LIMIT 10;
