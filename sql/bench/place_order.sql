\set cid random(1, 50000)
\set wid random(2, 21)
\set pid random_zipfian(1, 3000, 1.2)
SELECT core.try_place_order(
  :cid::int,
  :wid::int,
  jsonb_build_array(jsonb_build_object('product_id', :pid::int, 'qty', 1))
);
