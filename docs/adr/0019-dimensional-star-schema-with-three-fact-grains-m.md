# ADR-019: Dimensional Star Schema with Three Fact Grains & Monthly Inventory Snapshots

- **Status:** Accepted (Phase 5)
- **Context:** Normalized OLTP revenue aggregation across recursive categories took `662.19 ms`. Daily batch snapshots across 21 stores × 3,000 SKUs × 365 days (~23M rows) would be oversized for single-node analytics.
- **Decision:** Build three explicit fact grains in `analytics`: `fact_sales` (transaction grain, delivered order lines, trailing 7-day watermark idempotent upsert), `fact_inventory_snapshot` (monthly month-end densified balance), and `fact_purchase_order_line` (accumulating snapshot updated across PO milestones), with `-1` Unknown members in every dimension.
- **Consequences:**
  - *Pros:* Star queries drop category-store monthly aggregation from `662.19 ms` to `93.22 ms` (`7.1x`), and `mv_star_monthly_cat_sales` drops it to `0.20 ms`.
