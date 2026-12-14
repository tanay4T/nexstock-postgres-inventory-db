SELECT DISTINCT ON (p.product_id)
  p.product_id, p.sku, b.batch_code, b.expiry_date
FROM core.products p
INNER JOIN core.batches b ON b.product_id = p.product_id
ORDER BY p.product_id, b.expiry_date DESC, b.batch_id DESC
LIMIT 200;
