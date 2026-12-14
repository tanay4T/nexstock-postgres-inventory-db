SELECT
  s.supplier_id,
  s.name,
  COUNT(*) FILTER (WHERE g.received_at::date > po.expected_delivery_date) AS late_deliveries,
  ROUND(AVG(GREATEST(0, g.received_at::date - po.expected_delivery_date)), 2) AS avg_delay_days
FROM core.suppliers s
INNER JOIN core.purchase_orders po ON po.supplier_id = s.supplier_id
INNER JOIN core.grns g             ON g.po_id        = po.po_id
GROUP BY s.supplier_id, s.name
ORDER BY late_deliveries DESC;
