-- 003_catalogue.sql
-- Catalogue tables: categories, brands, products, product_prices (SCD Type 2).

CREATE TABLE core.categories (
  category_id        INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  parent_category_id INT REFERENCES core.categories(category_id),
  name               VARCHAR(100) NOT NULL,
  is_leaf            BOOLEAN NOT NULL DEFAULT TRUE,
  is_returnable      BOOLEAN NOT NULL DEFAULT TRUE,
  return_window_days SMALLINT NOT NULL DEFAULT 7 CHECK (return_window_days >= 0),
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_categories_parent_name UNIQUE NULLS NOT DISTINCT (parent_category_id, name)
);

COMMENT ON TABLE core.categories IS 'Self-referencing product category hierarchy (arbitrary depth).';
COMMENT ON COLUMN core.categories.category_id IS 'Surrogate primary key for category.';
COMMENT ON COLUMN core.categories.parent_category_id IS 'Parent category ID; NULL indicates a top-level root category.';
COMMENT ON COLUMN core.categories.name IS 'Display name of the category.';
COMMENT ON COLUMN core.categories.is_leaf IS 'True when category is a leaf node eligible to hold products.';
COMMENT ON COLUMN core.categories.is_returnable IS 'Whether products in this category can be returned after delivery.';
COMMENT ON COLUMN core.categories.return_window_days IS 'Allowed days after delivery for customer returns.';
COMMENT ON COLUMN core.categories.created_at IS 'Timestamp when category record was created.';

CREATE TABLE core.brands (
  brand_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name       VARCHAR(100) NOT NULL CONSTRAINT uq_brands_name UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE core.brands IS 'Product manufacturers and FMCG brands.';
COMMENT ON COLUMN core.brands.brand_id IS 'Surrogate primary key for brand.';
COMMENT ON COLUMN core.brands.name IS 'Unique brand name.';
COMMENT ON COLUMN core.brands.created_at IS 'Timestamp when brand record was created.';

CREATE TABLE core.products (
  product_id      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sku             VARCHAR(40) NOT NULL CONSTRAINT uq_products_sku UNIQUE,
  name            VARCHAR(200) NOT NULL,
  category_id     INT NOT NULL REFERENCES core.categories(category_id),
  brand_id        INT NOT NULL REFERENCES core.brands(brand_id),
  unit_of_measure VARCHAR(30) NOT NULL,
  mrp             core.money_inr NOT NULL CHECK (mrp > 0),
  selling_price   core.money_inr NOT NULL CHECK (selling_price > 0),
  reorder_level   INT NOT NULL DEFAULT 20 CHECK (reorder_level >= 0),
  is_active       BOOLEAN NOT NULL DEFAULT TRUE,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_products_selling_le_mrp CHECK (selling_price <= mrp)
);

COMMENT ON TABLE core.products IS 'Sellable SKUs stocked across NexStock warehouses and dark stores.';
COMMENT ON COLUMN core.products.product_id IS 'Surrogate primary key for product SKU.';
COMMENT ON COLUMN core.products.sku IS 'Unique stock keeping unit identifier.';
COMMENT ON COLUMN core.products.name IS 'Customer-facing product title including pack size.';
COMMENT ON COLUMN core.products.category_id IS 'Leaf category reference.';
COMMENT ON COLUMN core.products.brand_id IS 'Brand reference.';
COMMENT ON COLUMN core.products.unit_of_measure IS 'Pack unit or weight (e.g., 500ml, 1kg, 6pcs).';
COMMENT ON COLUMN core.products.mrp IS 'Maximum Retail Price printed on pack; selling price cannot exceed MRP.';
COMMENT ON COLUMN core.products.selling_price IS 'Current active selling price; must not exceed MRP.';
COMMENT ON COLUMN core.products.reorder_level IS 'Minimum store stock threshold before triggering a reorder alert.';
COMMENT ON COLUMN core.products.is_active IS 'Whether SKU is currently active for sale.';
COMMENT ON COLUMN core.products.created_at IS 'Timestamp when product was created.';
COMMENT ON COLUMN core.products.updated_at IS 'Timestamp of last product attribute update.';

CREATE TABLE core.product_prices (
  price_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id    INT NOT NULL REFERENCES core.products(product_id),
  selling_price core.money_inr NOT NULL CHECK (selling_price > 0),
  mrp           core.money_inr NOT NULL CHECK (mrp > 0),
  valid_from    TIMESTAMPTZ NOT NULL DEFAULT now(),
  valid_to      TIMESTAMPTZ,
  is_current    BOOLEAN NOT NULL DEFAULT TRUE,
  CONSTRAINT chk_product_prices_le_mrp CHECK (selling_price <= mrp),
  CONSTRAINT chk_product_prices_window CHECK (valid_to IS NULL OR valid_to > valid_from),
  CONSTRAINT excl_product_prices_no_overlap EXCLUDE USING gist (
    product_id WITH =,
    tstzrange(valid_from, COALESCE(valid_to, 'infinity'::timestamptz), '[)') WITH &&
  )
);

COMMENT ON TABLE core.product_prices IS 'SCD Type 2 historical selling prices and MRP per product.';
COMMENT ON COLUMN core.product_prices.price_id IS 'Surrogate primary key for price history row.';
COMMENT ON COLUMN core.product_prices.product_id IS 'Product whose price changed.';
COMMENT ON COLUMN core.product_prices.selling_price IS 'Historical selling price during [valid_from, valid_to).';
COMMENT ON COLUMN core.product_prices.mrp IS 'MRP effective during [valid_from, valid_to).';
COMMENT ON COLUMN core.product_prices.valid_from IS 'Inclusive start timestamp of this price version.';
COMMENT ON COLUMN core.product_prices.valid_to IS 'Exclusive end timestamp; NULL when current.';
COMMENT ON COLUMN core.product_prices.is_current IS 'True for the single currently active price version per product.';
