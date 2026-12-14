-- 001_catalogue_inventory_fns.sql
-- Day 12: SQL and PL/pgSQL functions for stock lookup, expiry, reorder suggestions, and hybrid search.

CREATE OR REPLACE FUNCTION core.fn_stock_on_hand(p_warehouse INT, p_product INT)
RETURNS BIGINT
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(SUM(quantity), 0)::BIGINT
  FROM core.stock_levels
  WHERE warehouse_id = p_warehouse
    AND product_id   = p_product;
$$;

COMMENT ON FUNCTION core.fn_stock_on_hand(INT, INT) IS 'Returns total physical stock on hand across all batches for a warehouse and SKU.';

CREATE OR REPLACE FUNCTION core.fn_days_to_expiry(p_batch_id INT)
RETURNS INT
LANGUAGE sql
STABLE
AS $$
  SELECT (expiry_date - CURRENT_DATE)::INT
  FROM core.batches
  WHERE batch_id = p_batch_id;
$$;

COMMENT ON FUNCTION core.fn_days_to_expiry(INT) IS 'Returns signed calendar days remaining until batch expiry (negative if expired).';

CREATE OR REPLACE FUNCTION core.fn_suggest_reorder(p_warehouse_id INT)
RETURNS TABLE (
  product_id          INT,
  sku                 VARCHAR,
  product_name        VARCHAR,
  current_stock       BIGINT,
  reorder_level       INT,
  sold_last_14d       BIGINT,
  suggested_order_qty BIGINT
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
  RETURN QUERY
  WITH stock AS (
    SELECT sl.product_id, COALESCE(SUM(sl.quantity - sl.reserved_quantity), 0)::BIGINT AS avail
    FROM core.stock_levels sl
    WHERE sl.warehouse_id = p_warehouse_id
    GROUP BY sl.product_id
  ),
  sales_14d AS (
    SELECT oi.product_id, COALESCE(SUM(oi.quantity), 0)::BIGINT AS qty_14d
    FROM core.order_items oi
    INNER JOIN core.orders o ON o.order_id = oi.order_id
    WHERE o.warehouse_id = p_warehouse_id
      AND o.status <> 'CANCELLED'
      AND o.placed_at >= now() - INTERVAL '14 days'
    GROUP BY oi.product_id
  )
  SELECT
    p.product_id,
    p.sku,
    p.name AS product_name,
    COALESCE(st.avail, 0)::BIGINT AS current_stock,
    p.reorder_level,
    COALESCE(s14.qty_14d, 0)::BIGINT AS sold_last_14d,
    GREATEST(
      p.reorder_level * 2 - COALESCE(st.avail, 0),
      COALESCE(s14.qty_14d, 0) - COALESCE(st.avail, 0),
      10
    )::BIGINT AS suggested_order_qty
  FROM core.products p
  LEFT JOIN stock st      ON st.product_id  = p.product_id
  LEFT JOIN sales_14d s14 ON s14.product_id = p.product_id
  WHERE p.is_active = TRUE
    AND COALESCE(st.avail, 0) < p.reorder_level
  ORDER BY (p.reorder_level - COALESCE(st.avail, 0)) DESC, sold_last_14d DESC;
END;
$$;

COMMENT ON FUNCTION core.fn_suggest_reorder(INT) IS 'Suggests replenishment quantities for a dark store using current stock vs reorder_level and 14-day sales velocity.';

CREATE OR REPLACE FUNCTION core.search_products(p_query TEXT, p_limit INT DEFAULT 10)
RETURNS TABLE (
  product_id    INT,
  sku           VARCHAR,
  name          VARCHAR,
  selling_price NUMERIC,
  score         REAL
)
LANGUAGE sql
STABLE
AS $$
  WITH fts AS (
    SELECT
      p.product_id,
      p.sku,
      p.name,
      COALESCE(pp.selling_price, 0)::numeric AS selling_price,
      (ts_rank(p.search_vector, q) + 0.5)::real AS score
    FROM core.products p
    LEFT JOIN core.product_prices pp
      ON pp.product_id = p.product_id AND pp.valid_to IS NULL
    CROSS JOIN websearch_to_tsquery('english', p_query) q
    WHERE p.search_vector @@ q
  ),
  fuzzy AS (
    SELECT
      p.product_id,
      p.sku,
      p.name,
      COALESCE(pp.selling_price, 0)::numeric AS selling_price,
      GREATEST(similarity(p.name, p_query), word_similarity(p_query, p.name))::real AS score
    FROM core.products p
    LEFT JOIN core.product_prices pp
      ON pp.product_id = p.product_id AND pp.valid_to IS NULL
    WHERE p.name % p_query
       OR p_query <% p.name
       OR word_similarity(p_query, p.name) >= 0.35
  ),
  combined AS (
    SELECT * FROM fts
    UNION ALL
    SELECT * FROM fuzzy
  ),
  best AS (
    SELECT DISTINCT ON (c.product_id)
      c.product_id, c.sku, c.name, c.selling_price, c.score
    FROM combined c
    ORDER BY c.product_id, c.score DESC
  )
  SELECT b.product_id, b.sku, b.name, b.selling_price, b.score
  FROM best b
  ORDER BY b.score DESC, b.product_id
  LIMIT p_limit;
$$;

COMMENT ON FUNCTION core.search_products(TEXT, INT) IS 'Hybrid full-text (websearch_to_tsquery) + pg_trgm fuzzy product search.';
