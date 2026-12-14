SELECT COUNT(*), COALESCE(SUM(total_amount), 0)
FROM core.orders
WHERE warehouse_id = 3
  AND date_trunc('day', placed_at AT TIME ZONE 'UTC') = DATE '2026-11-15';
