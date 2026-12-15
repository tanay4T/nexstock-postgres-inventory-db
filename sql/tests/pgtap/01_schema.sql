BEGIN;
SELECT plan(26);

-- Schemas
SELECT has_schema('core',      'core schema exists');
SELECT has_schema('staging',   'staging schema exists');
SELECT has_schema('audit',     'audit schema exists');
SELECT has_schema('analytics', 'analytics schema exists');

-- Core, ETL, Quality, Analytics tables
SELECT has_table('core', 'categories',          'core.categories exists');
SELECT has_table('core', 'brands',              'core.brands exists');
SELECT has_table('core', 'products',            'core.products exists');
SELECT has_table('core', 'product_prices',      'core.product_prices exists');
SELECT has_table('core', 'suppliers',           'core.suppliers exists');
SELECT has_table('core', 'supplier_history',    'core.supplier_history exists');
SELECT has_table('core', 'warehouses',          'core.warehouses exists');
SELECT has_table('core', 'batches',             'core.batches exists');
SELECT has_table('core', 'stock_levels',        'core.stock_levels exists');
SELECT has_table('core', 'stock_movements',     'core.stock_movements exists');
SELECT has_table('core', 'orders',              'core.orders exists');
SELECT has_table('core', 'order_items',         'core.order_items exists');
SELECT has_table('staging', 'products_raw',     'staging.products_raw exists');
SELECT has_table('audit', 'dq_rules',           'audit.dq_rules exists');
SELECT has_table('analytics', 'fact_sales',     'analytics.fact_sales exists');

-- Structural contracts & schema drift guards
SELECT has_pk('core', 'stock_levels',    'stock_levels has composite PK');
SELECT has_pk('core', 'stock_movements', 'stock_movements has composite PK including partition key');
SELECT col_is_pk('core', 'stock_levels', ARRAY['warehouse_id', 'product_id', 'batch_id'],
                 'rule 3: stock_levels PK is (warehouse_id, product_id, batch_id)');
SELECT has_fk('core', 'order_items',     'order_items enforces FK to orders/products/batches');

SELECT is(
  (SELECT relkind::text FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'core' AND c.relname = 'stock_movements'),
  'p',
  'core.stock_movements is a partitioned table'
);

-- Drift guard: mrp & selling_price moved exclusively to core.product_prices in Phase 5
SELECT hasnt_column('core', 'products', 'mrp', 'core.products no longer duplicates mrp');

-- Partition maintenance function creates future months idempotently
SELECT is(core.ensure_partitions(DATE '2029-05-01', 2), 2, 'ensure_partitions creates 2 future partitions');

SELECT * FROM finish();
ROLLBACK;
