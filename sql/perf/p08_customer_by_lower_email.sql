SELECT customer_id, full_name, phone, email
FROM core.customers
WHERE lower(email) = 'cust12345@nexstock.in';
