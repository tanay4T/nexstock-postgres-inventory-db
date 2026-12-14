SELECT movement_id, moved_at, movement_type, batch_id, quantity
FROM core.stock_movements
WHERE warehouse_id = 2
  AND product_id = 42
  AND moved_at >= TIMESTAMPTZ '2026-11-01 00:00:00+00'
  AND moved_at <  TIMESTAMPTZ '2026-12-01 00:00:00+00'
ORDER BY moved_at DESC, movement_id DESC;
