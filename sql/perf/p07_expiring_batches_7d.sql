SELECT batch_id, product_id, batch_code, expiry_date, unit_cost
FROM core.batches
WHERE expiry_date BETWEEN DATE '2026-12-26' AND DATE '2027-01-05'
ORDER BY expiry_date ASC;
