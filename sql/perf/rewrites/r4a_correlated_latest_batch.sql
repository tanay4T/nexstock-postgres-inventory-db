SELECT p.product_id, p.sku, b.batch_code, b.expiry_date
FROM core.products p
INNER JOIN core.batches b ON b.product_id = p.product_id
WHERE b.batch_id = (
  SELECT b2.batch_id
  FROM core.batches b2
  WHERE b2.product_id = p.product_id
  ORDER BY b2.expiry_date DESC, b2.batch_id DESC
  LIMIT 1
)
ORDER BY p.product_id
LIMIT 200;
