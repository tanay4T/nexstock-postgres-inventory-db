-- 013_phase5_prep.sql
-- Phase 5 preparation:
--   1. Make core.product_prices the single source of truth for MRP & selling_price.
--   2. Give core.products.unit_of_measure a default ('1pc') for ETL loads.
--   3. Add city, payment_terms_days, updated_at to core.suppliers (for SCD2 supplier_history)
--      and city to core.customers (for masked views & column-level RBAC).
--   4. Create core.v_category_paths view for leaf-category path resolution in ETL.

ALTER TABLE core.products
  ALTER COLUMN unit_of_measure SET DEFAULT '1pc';

-- Backfill any product missing a current product_prices row before dropping columns
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'core' AND table_name = 'products' AND column_name = 'mrp'
  ) THEN
    INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
    SELECT p.product_id, p.selling_price, p.mrp, p.created_at, NULL, TRUE
    FROM core.products p
    WHERE NOT EXISTS (
      SELECT 1 FROM core.product_prices pp
      WHERE pp.product_id = p.product_id AND pp.valid_to IS NULL
    );

    ALTER TABLE core.products
      DROP COLUMN mrp,
      DROP COLUMN selling_price;
  END IF;
END $$;

ALTER TABLE core.suppliers
  ADD COLUMN IF NOT EXISTS city               TEXT,
  ADD COLUMN IF NOT EXISTS payment_terms_days INT NOT NULL DEFAULT 15,
  ADD COLUMN IF NOT EXISTS updated_at         TIMESTAMPTZ NOT NULL DEFAULT now();

ALTER TABLE core.customers
  ADD COLUMN IF NOT EXISTS city TEXT;

CREATE OR REPLACE VIEW core.v_category_paths AS
WITH RECURSIVE tree AS (
  SELECT
    category_id,
    parent_category_id,
    name,
    is_leaf,
    name::text AS path
  FROM core.categories
  WHERE parent_category_id IS NULL
  UNION ALL
  SELECT
    c.category_id,
    c.parent_category_id,
    c.name,
    c.is_leaf,
    t.path || ' > ' || c.name
  FROM core.categories c
  INNER JOIN tree t ON t.category_id = c.parent_category_id
)
SELECT category_id, path
FROM tree
WHERE is_leaf = TRUE;

COMMENT ON VIEW core.v_category_paths IS 'Leaf category IDs mapped to full breadcrumb paths (e.g. Beverages > Tea & Coffee > Leaf & Dust Tea - Regular).';
