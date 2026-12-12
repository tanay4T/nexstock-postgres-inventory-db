-- 009_product_bundles.sql
-- Day 9: Bill of Materials (BOM) for combo bundles (bundles can contain other bundles).

CREATE TABLE IF NOT EXISTS core.product_bundles (
  bundle_id    INT NOT NULL REFERENCES core.products(product_id),
  component_id INT NOT NULL REFERENCES core.products(product_id),
  quantity     INT NOT NULL CHECK (quantity > 0),
  PRIMARY KEY (bundle_id, component_id),
  CONSTRAINT chk_bundles_no_self_ref CHECK (bundle_id <> component_id)
);

COMMENT ON TABLE core.product_bundles IS 'Bill of Materials mapping combo bundle SKUs to component SKUs (supports nested bundles).';
COMMENT ON COLUMN core.product_bundles.bundle_id IS 'Parent bundle product SKU.';
COMMENT ON COLUMN core.product_bundles.component_id IS 'Child component SKU or sub-bundle SKU.';
COMMENT ON COLUMN core.product_bundles.quantity IS 'Units of component_id required per 1 unit of bundle_id.';

-- Seed 25 bundle component rows (including 2-level and 3-level nested bundles)
-- Idempotent insert guarded by existing product IDs
INSERT INTO core.product_bundles (bundle_id, component_id, quantity)
SELECT v.bundle_id, v.component_id, v.quantity
FROM (VALUES
  -- Breakfast Combo (2901) = Milk + Bread + Eggs
  (2901, 1, 2),
  (2901, 2, 1),
  (2901, 3, 1),
  -- Chai Time Combo (2902) = Tea + Biscuits + Sugar
  (2902, 4, 1),
  (2902, 5, 2),
  (2902, 6, 1),
  -- Weekend Family Brunch (2903) = Breakfast Combo (nested!) + Butter + Juice
  (2903, 2901, 1),
  (2903, 7, 1),
  (2903, 8, 2),
  -- Mega Hosting Box (2904) = Weekend Family Brunch (3-level nested!) + Chai Time Combo + Chips
  (2904, 2903, 1),
  (2904, 2902, 1),
  (2904, 9, 2),
  -- Monthly Staples Starter (2905)
  (2905, 10, 1),
  (2905, 11, 2),
  (2905, 12, 1),
  -- Salad & Smoothie Pack (2906)
  (2906, 13, 2),
  (2906, 14, 1),
  (2906, 15, 1),
  -- Movie Night Snack Pack (2907)
  (2907, 16, 2),
  (2907, 17, 2),
  (2907, 18, 1),
  -- Quick Dinner Pack (2908)
  (2908, 19, 2),
  (2908, 20, 1),
  -- Fitness Morning Pack (2909)
  (2909, 21, 1),
  (2909, 22, 2),
  -- Home Care Refill Combo (2910)
  (2910, 23, 1),
  (2910, 24, 1),
  (2910, 25, 2)
) AS v(bundle_id, component_id, quantity)
WHERE EXISTS (SELECT 1 FROM core.products p WHERE p.product_id = v.bundle_id)
  AND EXISTS (SELECT 1 FROM core.products p WHERE p.product_id = v.component_id)
ON CONFLICT (bundle_id, component_id) DO NOTHING;
