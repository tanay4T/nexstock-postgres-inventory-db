SELECT COUNT(*), COALESCE(SUM(total_amount), 0)
FROM core.orders
WHERE warehouse_id = 3
  AND placed_at >= TIMESTAMPTZ '2026-11-15 00:00:00+00'
  AND placed_at <  TIMESTAMPTZ '2026-11-16 00:00:00+00';
