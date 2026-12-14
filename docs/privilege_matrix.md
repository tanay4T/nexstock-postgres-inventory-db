# NexStock Privilege Matrix & Active RLS Policies

## Role-to-Object Privilege Matrix

| Role | Object | SELECT | INSERT | UPDATE | DELETE |
| --- | --- | --- | --- | --- | --- |
| `nx_admin` | `analytics.dim_customer` | True | True | True | True |
| `nx_admin` | `analytics.dim_date` | True | True | True | True |
| `nx_admin` | `analytics.dim_product` | True | True | True | True |
| `nx_admin` | `analytics.dim_supplier` | True | True | True | True |
| `nx_admin` | `analytics.dim_warehouse` | True | True | True | True |
| `nx_admin` | `analytics.etl_watermark` | True | True | True | True |
| `nx_admin` | `analytics.fact_inventory_snapshot` | True | True | True | True |
| `nx_admin` | `analytics.fact_purchase_order_line` | True | True | True | True |
| `nx_admin` | `analytics.fact_sales` | True | True | True | True |
| `nx_admin` | `analytics.mv_daily_sales` | True | True | True | True |
| `nx_admin` | `analytics.mv_product_abc` | True | True | True | True |
| `nx_admin` | `analytics.mv_star_monthly_cat_sales` | True | True | True | True |
| `nx_admin` | `audit.audit_log` | True | True | True | True |
| `nx_admin` | `audit.change_log` | True | True | True | True |
| `nx_admin` | `audit.dq_results` | True | True | True | True |
| `nx_admin` | `audit.dq_rules` | True | True | True | True |
| `nx_admin` | `audit.etl_run_log` | True | True | True | True |
| `nx_admin` | `audit.order_failures` | True | True | True | True |
| `nx_admin` | `audit.rejected_rows` | True | True | True | True |
| `nx_admin` | `audit.v_dq_latest` | True | True | True | True |
| `nx_admin` | `audit.v_dq_score` | True | True | True | True |
| `nx_admin` | `core.addresses` | True | True | True | True |
| `nx_admin` | `core.batches` | True | True | True | True |
| `nx_admin` | `core.brands` | True | True | True | True |
| `nx_admin` | `core.categories` | True | True | True | True |
| `nx_admin` | `core.customers` | True | True | True | True |
| `nx_admin` | `core.delivery_riders` | True | True | True | True |
| `nx_admin` | `core.employees` | True | True | True | True |
| `nx_admin` | `core.grn_items` | True | True | True | True |
| `nx_admin` | `core.grns` | True | True | True | True |
| `nx_admin` | `core.order_items` | True | True | True | True |
| `nx_admin` | `core.orders` | True | True | True | True |
| `nx_admin` | `core.payments` | True | True | True | True |
| `nx_admin` | `core.product_bundles` | True | True | True | True |
| `nx_admin` | `core.product_prices` | True | True | True | True |
| `nx_admin` | `core.products` | True | True | True | True |
| `nx_admin` | `core.purchase_order_items` | True | True | True | True |
| `nx_admin` | `core.purchase_orders` | True | True | True | True |
| `nx_admin` | `core.reorder_alerts` | True | True | True | True |
| `nx_admin` | `core.return_items` | True | True | True | True |
| `nx_admin` | `core.returns` | True | True | True | True |
| `nx_admin` | `core.stock_levels` | True | True | True | True |
| `nx_admin` | `core.stock_movements` | True | True | True | True |
| `nx_admin` | `core.stock_transfer_items` | True | True | True | True |
| `nx_admin` | `core.stock_transfers` | True | True | True | True |
| `nx_admin` | `core.supplier_history` | True | True | True | True |
| `nx_admin` | `core.supplier_products` | True | True | True | True |
| `nx_admin` | `core.suppliers` | True | True | True | True |
| `nx_admin` | `core.v_active_stores` | True | True | True | True |
| `nx_admin` | `core.v_category_paths` | True | True | True | True |
| `nx_admin` | `core.v_current_stock` | True | True | True | True |
| `nx_admin` | `core.v_expiring_batches` | True | True | True | True |
| `nx_admin` | `core.v_order_summary` | True | True | True | True |
| `nx_admin` | `core.v_reorder_alerts` | True | True | True | True |
| `nx_admin` | `core.warehouses` | True | True | True | True |
| `nx_admin` | `core.wastage_records` | True | True | True | True |
| `nx_admin` | `staging.products_clean` | True | True | True | True |
| `nx_admin` | `staging.products_raw` | True | True | True | True |
| `nx_admin` | `staging.stg_orders` | True | True | True | True |
| `nx_admin` | `staging.stg_products` | True | True | True | True |
| `nx_admin` | `staging.stg_stock_movements` | True | True | True | True |
| `nx_analyst` | `analytics.dim_customer` | True | False | False | False |
| `nx_analyst` | `analytics.dim_date` | True | False | False | False |
| `nx_analyst` | `analytics.dim_product` | True | False | False | False |
| `nx_analyst` | `analytics.dim_supplier` | True | False | False | False |
| `nx_analyst` | `analytics.dim_warehouse` | True | False | False | False |
| `nx_analyst` | `analytics.etl_watermark` | True | False | False | False |
| `nx_analyst` | `analytics.fact_inventory_snapshot` | True | False | False | False |
| `nx_analyst` | `analytics.fact_purchase_order_line` | True | False | False | False |
| `nx_analyst` | `analytics.fact_sales` | True | False | False | False |
| `nx_analyst` | `analytics.mv_daily_sales` | True | False | False | False |
| `nx_analyst` | `analytics.mv_product_abc` | True | False | False | False |
| `nx_analyst` | `analytics.mv_star_monthly_cat_sales` | True | False | False | False |
| `nx_analyst` | `analytics.v_customers_masked` | True | False | False | False |
| `nx_analyst` | `core.brands` | True | False | False | False |
| `nx_analyst` | `core.categories` | True | False | False | False |
| `nx_analyst` | `core.product_prices` | True | False | False | False |
| `nx_analyst` | `core.products` | True | False | False | False |
| `nx_analyst` | `core.supplier_history` | True | False | False | False |
| `nx_analyst` | `core.supplier_products` | True | False | False | False |
| `nx_analyst` | `core.suppliers` | True | False | False | False |
| `nx_analyst` | `core.warehouses` | True | False | False | False |
| `nx_readonly` | `analytics.dim_customer` | True | False | False | False |
| `nx_readonly` | `analytics.dim_date` | True | False | False | False |
| `nx_readonly` | `analytics.dim_product` | True | False | False | False |
| `nx_readonly` | `analytics.dim_supplier` | True | False | False | False |
| `nx_readonly` | `analytics.dim_warehouse` | True | False | False | False |
| `nx_readonly` | `analytics.etl_watermark` | True | False | False | False |
| `nx_readonly` | `analytics.fact_inventory_snapshot` | True | False | False | False |
| `nx_readonly` | `analytics.fact_purchase_order_line` | True | False | False | False |
| `nx_readonly` | `analytics.fact_sales` | True | False | False | False |
| `nx_readonly` | `analytics.mv_daily_sales` | True | False | False | False |
| `nx_readonly` | `analytics.mv_product_abc` | True | False | False | False |
| `nx_readonly` | `analytics.mv_star_monthly_cat_sales` | True | False | False | False |
| `nx_readonly` | `analytics.v_customers_masked` | True | False | False | False |
| `nx_warehouse_clerk` | `core.batches` | True | False | False | False |
| `nx_warehouse_clerk` | `core.brands` | True | False | False | False |
| `nx_warehouse_clerk` | `core.categories` | True | False | False | False |
| `nx_warehouse_clerk` | `core.order_items` | True | False | False | False |
| `nx_warehouse_clerk` | `core.orders` | True | False | False | False |
| `nx_warehouse_clerk` | `core.product_prices` | True | False | False | False |
| `nx_warehouse_clerk` | `core.products` | True | False | False | False |
| `nx_warehouse_clerk` | `core.stock_levels` | True | False | False | False |
| `nx_warehouse_clerk` | `core.stock_movements` | True | False | False | False |
| `nx_warehouse_clerk` | `core.v_current_stock` | True | False | False | False |
| `nx_warehouse_clerk` | `core.v_expiring_batches` | True | False | False | False |
| `nx_warehouse_clerk` | `core.v_order_summary` | True | False | False | False |
| `nx_warehouse_clerk` | `core.v_reorder_alerts` | True | False | False | False |
| `nx_warehouse_clerk` | `core.warehouses` | True | False | False | False |
| `nx_warehouse_clerk` | `core.wastage_records` | True | False | False | False |

## Active Row-Level Security Policies (`pg_policies`)

| Table | Policy | Roles | Command | Using Expression |
| --- | --- | --- | --- | --- |
| `core.order_items` | `admin_write` | `['nx_admin']` | `ALL` | `true` |
| `core.order_items` | `via_order` | `['public']` | `SELECT` | `(EXISTS ( SELECT 1
   FROM core.orders o
  WHERE (o.order_id = order_items.order_id)))` |
| `core.orders` | `admin_write` | `['nx_admin']` | `ALL` | `true` |
| `core.orders` | `wh_read` | `['public']` | `SELECT` | `(warehouse_id = ANY (core.visible_warehouses()))` |
| `core.stock_levels` | `admin_write` | `['nx_admin']` | `ALL` | `true` |
| `core.stock_levels` | `wh_read` | `['public']` | `SELECT` | `(warehouse_id = ANY (core.visible_warehouses()))` |
| `core.stock_movements` | `admin_write` | `['nx_admin']` | `ALL` | `true` |
| `core.stock_movements` | `wh_read` | `['public']` | `SELECT` | `(warehouse_id = ANY (core.visible_warehouses()))` |
| `core.wastage_records` | `admin_write` | `['nx_admin']` | `ALL` | `true` |
| `core.wastage_records` | `wh_read` | `['public']` | `SELECT` | `(warehouse_id = ANY (core.visible_warehouses()))` |
