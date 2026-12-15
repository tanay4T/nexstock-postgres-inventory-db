# ADR-003: SCD Type 2 History for Prices & Supplier Costs + Order-Line Snapshots

- **Status:** Accepted
- **Context:** Prices and supplier contract costs change frequently, and historical sales/margin analytics (including Q18: *"What was the price on a given past date?"*) must stay accurate without retroactive recalculation.
- **Decision:** Model `core.product_prices` and `core.supplier_products` as SCD Type 2 tables (`valid_from`, `valid_to`, `is_current`), guarded by a PostgreSQL `EXCLUDE USING gist` constraint on overlapping time ranges. Additionally, **denormalize `unit_price` and `unit_mrp` onto `core.order_items`** at order placement time.
- **Alternatives Considered:** Joining `order_items` to `product_prices` using `orders.placed_at BETWEEN valid_from AND valid_to` for every sales query.
- **Consequences:**
  - *Pros:* Instant order-total and revenue aggregation without range joins, and immunity to late price backfills or discounts.
  - *Cons:* Slight storage overhead (two `NUMERIC(12,2)` columns per order item).
