-- 010_products_search_jsonb.sql
-- Day 12: Full-text search (tsvector), trigram fuzzy search (pg_trgm), JSONB attributes, and TEXT[] tags.

CREATE EXTENSION IF NOT EXISTS pg_trgm;
ALTER DATABASE nexstock SET pg_trgm.word_similarity_threshold = 0.35;

ALTER TABLE core.products
  ADD COLUMN IF NOT EXISTS description TEXT,
  ADD COLUMN IF NOT EXISTS attributes  JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS tags        TEXT[] NOT NULL DEFAULT '{}'::text[];

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'core'
      AND table_name   = 'products'
      AND column_name  = 'search_vector'
  ) THEN
    ALTER TABLE core.products
      ADD COLUMN search_vector tsvector GENERATED ALWAYS AS (
        setweight(to_tsvector('english', coalesce(name, '')), 'A') ||
        setweight(to_tsvector('english', coalesce(description, '')), 'B')
      ) STORED;
  END IF;
END $$;

COMMENT ON COLUMN core.products.description IS 'Rich product description indexed for full-text search.';
COMMENT ON COLUMN core.products.attributes IS 'Structured JSONB pack metadata (pack_size, veg, organic, allergens).';
COMMENT ON COLUMN core.products.tags IS 'Searchable marketing and dietary tags array.';
COMMENT ON COLUMN core.products.search_vector IS 'Generated weighted tsvector combining product name (A) and description (B).';

-- Populate realistic descriptions, JSONB attributes, and tags from category/brand metadata
UPDATE core.products p
SET
  description = format(
    '%s by %s (%s). %s',
    c.name,
    b.name,
    p.unit_of_measure,
    CASE
      WHEN p.name ILIKE '%Organic%' THEN 'Certified organic daily essential.'
      WHEN c.name ILIKE '%Milk%' OR c.name ILIKE '%Dairy%' OR c.name ILIKE '%Paneer%' OR c.name ILIKE '%Butter%'
        THEN CASE WHEN p.product_id % 2 = 0 THEN 'Farm fresh unsalted dairy essential.' ELSE 'Rich salted classic dairy pack.' END
      ELSE 'Quick-commerce 10-minute delivery essential.'
    END
  ),
  attributes = jsonb_build_object(
    'pack_size', p.unit_of_measure,
    'veg', NOT (c.name ILIKE '%Eggs%' OR c.name ILIKE '%Dog Food%' OR c.name ILIKE '%Cat Food%'),
    'organic', (p.name ILIKE '%Organic%'),
    'allergens', CASE
      WHEN c.name ILIKE '%Milk%' OR c.name ILIKE '%Curd%' OR c.name ILIKE '%Paneer%' OR c.name ILIKE '%Cheese%' OR c.name ILIKE '%Butter%'
        THEN '["milk"]'::jsonb
      WHEN c.name ILIKE '%Bread%' OR c.name ILIKE '%Biscuits%' OR c.name ILIKE '%Atta%' OR c.name ILIKE '%Noodles%'
        THEN '["gluten"]'::jsonb
      WHEN c.name ILIKE '%Almonds%' OR c.name ILIKE '%Peanut%'
        THEN '["nuts"]'::jsonb
      ELSE '[]'::jsonb
    END
  ),
  tags = ARRAY_REMOVE(ARRAY[
    lower(split_part(c.name, ' - ', 1)),
    CASE WHEN c.is_returnable THEN 'returnable' ELSE 'perishable' END,
    CASE WHEN p.name ILIKE '%Organic%' THEN 'organic' ELSE NULL END,
    CASE WHEN c.name ILIKE '%Milk%' OR c.name ILIKE '%Bread%' OR c.name ILIKE '%Eggs%' THEN 'breakfast' ELSE NULL END,
    CASE WHEN c.name ILIKE '%Milk%' OR c.name ILIKE '%Curd%' OR c.name ILIKE '%Paneer%' OR c.name ILIKE '%Butter%' THEN 'dairy' ELSE NULL END
  ], NULL)
FROM core.categories c, core.brands b
WHERE p.category_id = c.category_id
  AND p.brand_id    = b.brand_id
  AND p.description IS NULL;

CREATE INDEX IF NOT EXISTS idx_products_search    ON core.products USING GIN (search_vector);
CREATE INDEX IF NOT EXISTS idx_products_name_trgm ON core.products USING GIN (name gin_trgm_ops);
CREATE INDEX IF NOT EXISTS idx_products_attrs     ON core.products USING GIN (attributes jsonb_path_ops);
CREATE INDEX IF NOT EXISTS idx_products_tags      ON core.products USING GIN (tags);
