SELECT oi.order_item_id, oi.product_id, oi.batch_id, oi.quantity, oi.unit_price
FROM core.order_items oi
WHERE oi.order_id = 75000;
