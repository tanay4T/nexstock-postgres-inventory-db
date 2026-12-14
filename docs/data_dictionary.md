# NexStock Auto-Generated Data Dictionary

> Generated directly from PostgreSQL `information_schema.columns` and `COMMENT ON TABLE/COLUMN` metadata (`python/generate_data_dictionary.py`).

## `analytics.dim_customer`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `customer_key` | `INTEGER` | NO | `—` |  |
| `customer_id` | `INTEGER` | YES | `—` |  |
| `city` | `TEXT` | YES | `—` |  |
| `signup_date_key` | `INTEGER` | NO | `'-1'::integer` |  |
| `first_order_date_key` | `INTEGER` | NO | `'-1'::integer` |  |

## `analytics.dim_date`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `date_key` | `INTEGER` | NO | `—` |  |
| `full_date` | `DATE` | YES | `—` |  |
| `year` | `INTEGER` | YES | `—` |  |
| `quarter` | `INTEGER` | YES | `—` |  |
| `month` | `INTEGER` | YES | `—` |  |
| `month_name` | `TEXT` | YES | `—` |  |
| `week_of_year` | `INTEGER` | YES | `—` |  |
| `day_of_month` | `INTEGER` | YES | `—` |  |
| `day_of_week` | `INTEGER` | YES | `—` |  |
| `day_name` | `TEXT` | YES | `—` |  |
| `is_weekend` | `BOOLEAN` | YES | `—` |  |
| `fiscal_year` | `INTEGER` | YES | `—` |  |
| `is_festival` | `BOOLEAN` | NO | `false` |  |

## `analytics.dim_product`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `product_key` | `INTEGER` | NO | `—` |  |
| `product_id` | `INTEGER` | YES | `—` |  |
| `sku` | `TEXT` | YES | `—` |  |
| `name` | `TEXT` | YES | `—` |  |
| `brand_name` | `TEXT` | YES | `—` |  |
| `category_l1` | `TEXT` | YES | `—` |  |
| `category_l2` | `TEXT` | YES | `—` |  |
| `category_l3` | `TEXT` | YES | `—` |  |
| `is_active` | `BOOLEAN` | YES | `—` |  |

## `analytics.dim_supplier`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `supplier_key` | `INTEGER` | NO | `—` |  |
| `supplier_id` | `INTEGER` | YES | `—` |  |
| `supplier_code` | `TEXT` | YES | `—` |  |
| `name` | `TEXT` | YES | `—` |  |
| `city` | `TEXT` | YES | `—` |  |
| `payment_terms_days` | `INTEGER` | YES | `—` |  |
| `is_active` | `BOOLEAN` | YES | `—` |  |

## `analytics.dim_warehouse`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `warehouse_key` | `INTEGER` | NO | `—` |  |
| `warehouse_id` | `INTEGER` | YES | `—` |  |
| `warehouse_code` | `TEXT` | YES | `—` |  |
| `warehouse_name` | `TEXT` | YES | `—` |  |
| `warehouse_type` | `TEXT` | YES | `—` |  |
| `city` | `TEXT` | YES | `—` |  |

## `analytics.etl_watermark`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `fact_name` | `TEXT` | NO | `—` |  |
| `loaded_through` | `TIMESTAMP WITH TIME ZONE` | NO | `—` |  |

## `analytics.fact_inventory_snapshot`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `warehouse_key` | `INTEGER` | NO | `—` |  |
| `product_key` | `INTEGER` | NO | `—` |  |
| `date_key` | `INTEGER` | NO | `—` |  |
| `closing_qty` | `INTEGER` | NO | `—` |  |

## `analytics.fact_purchase_order_line`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `po_item_id` | `BIGINT` | NO | `—` |  |
| `po_id` | `BIGINT` | NO | `—` |  |
| `supplier_key` | `INTEGER` | NO | `—` |  |
| `warehouse_key` | `INTEGER` | NO | `—` |  |
| `product_key` | `INTEGER` | NO | `—` |  |
| `created_date_key` | `INTEGER` | NO | `—` |  |
| `expected_date_key` | `INTEGER` | NO | `—` |  |
| `first_received_date_key` | `INTEGER` | NO | `—` |  |
| `last_received_date_key` | `INTEGER` | NO | `—` |  |
| `ordered_qty` | `INTEGER` | NO | `—` |  |
| `received_qty` | `INTEGER` | NO | `—` |  |
| `unit_cost` | `NUMERIC` | NO | `—` |  |
| `days_late` | `INTEGER` | YES | `—` |  |

## `analytics.fact_sales`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `order_item_id` | `BIGINT` | NO | `—` |  |
| `order_id` | `BIGINT` | NO | `—` |  |
| `date_key` | `INTEGER` | NO | `—` |  |
| `product_key` | `INTEGER` | NO | `—` |  |
| `warehouse_key` | `INTEGER` | NO | `—` |  |
| `customer_key` | `INTEGER` | NO | `—` |  |
| `quantity` | `INTEGER` | NO | `—` |  |
| `unit_price` | `NUMERIC` | NO | `—` |  |
| `revenue` | `NUMERIC` | NO | `—` |  |
| `cost` | `NUMERIC` | NO | `—` |  |

## `analytics.v_customers_masked`

PII-masked customer view exposing only city, cohort date, and masked email/phone.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `customer_id` | `INTEGER` | YES | `—` |  |
| `city` | `TEXT` | YES | `—` |  |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` |  |
| `email_masked` | `TEXT` | YES | `—` |  |
| `phone_masked` | `TEXT` | YES | `—` |  |

## `audit.audit_log`

Immutable row-level change history for critical inventory and pricing tables.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `audit_id` | `BIGINT` | NO | `—` |  |
| `schema_name` | `CHARACTER VARYING` | NO | `—` |  |
| `table_name` | `CHARACTER VARYING` | NO | `—` |  |
| `operation` | `CHARACTER VARYING` | NO | `—` |  |
| `record_pk` | `JSONB` | NO | `—` |  |
| `old_row` | `JSONB` | YES | `—` |  |
| `new_row` | `JSONB` | YES | `—` |  |
| `changed_by` | `CHARACTER VARYING` | NO | `CURRENT_USER` |  |
| `changed_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` |  |

## `audit.change_log`

Trigger-populated row change history for master and workflow tables (answers Q19).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `log_id` | `BIGINT` | NO | `—` | Surrogate primary key for change log entry. |
| `table_name` | `TEXT` | NO | `—` | Schema-qualified table name (TG_TABLE_SCHEMA.TG_TABLE_NAME). |
| `operation` | `TEXT` | NO | `—` | DML operation: INSERT, UPDATE, or DELETE. |
| `old_data` | `JSONB` | YES | `—` | JSONB snapshot of row before UPDATE or DELETE. |
| `new_data` | `JSONB` | YES | `—` | JSONB snapshot of row after INSERT or UPDATE. |
| `changed_by` | `TEXT` | NO | `CURRENT_USER` | Database user executing the change. |
| `changed_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when change was logged. |

## `audit.dq_results`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `result_id` | `BIGINT` | NO | `—` |  |
| `run_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` |  |
| `rule_id` | `INTEGER` | NO | `—` |  |
| `failing_rows` | `BIGINT` | NO | `—` |  |
| `total_rows` | `BIGINT` | NO | `—` |  |

## `audit.dq_rules`

Catalog of declarative SQL data-quality rules across 6 dimensions (admin write-only trust boundary).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `rule_id` | `INTEGER` | NO | `—` |  |
| `table_name` | `TEXT` | NO | `—` |  |
| `dimension` | `TEXT` | NO | `—` |  |
| `severity` | `TEXT` | NO | `—` |  |
| `description` | `TEXT` | NO | `—` |  |
| `failing_rows_sql` | `TEXT` | NO | `—` |  |

## `audit.etl_run_log`

Execution telemetry, SHA-256 idempotency tracking, and row reconciliation counts per ETL run.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `run_id` | `BIGINT` | NO | `—` |  |
| `pipeline` | `TEXT` | NO | `—` |  |
| `source_file` | `TEXT` | YES | `—` |  |
| `file_sha256` | `TEXT` | YES | `—` |  |
| `started_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` |  |
| `finished_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` |  |
| `status` | `TEXT` | NO | `'RUNNING'::text` |  |
| `rows_read` | `INTEGER` | YES | `—` |  |
| `rows_inserted` | `INTEGER` | YES | `—` |  |
| `rows_updated` | `INTEGER` | YES | `—` |  |
| `rows_unchanged` | `INTEGER` | YES | `—` |  |
| `rows_rejected` | `INTEGER` | YES | `—` |  |
| `error_message` | `TEXT` | YES | `—` |  |

## `audit.order_failures`

Captures order placement failures (e.g. out-of-stock exceptions) from core.try_place_order (answers Q17).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `failure_id` | `BIGINT` | NO | `—` | Surrogate primary key for order failure record. |
| `customer_id` | `INTEGER` | NO | `—` | Customer attempting the order. |
| `warehouse_id` | `INTEGER` | NO | `—` | Target dark store. |
| `requested_items` | `JSONB` | NO | `—` | Requested JSONB items payload. |
| `error_message` | `TEXT` | NO | `—` | Captured SQLERRM explaining why order failed. |
| `failed_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp of failed attempt. |

## `audit.rejected_rows`

Quarantined raw rows captured in JSONB with explicit validation failure reasons.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `reject_id` | `BIGINT` | NO | `—` |  |
| `run_id` | `BIGINT` | NO | `—` |  |
| `source_table` | `TEXT` | NO | `—` |  |
| `source_row_num` | `BIGINT` | YES | `—` |  |
| `reason` | `TEXT` | NO | `—` |  |
| `raw_data` | `JSONB` | NO | `—` |  |
| `rejected_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` |  |

## `audit.v_dq_latest`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `result_id` | `BIGINT` | YES | `—` |  |
| `run_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` |  |
| `rule_id` | `INTEGER` | YES | `—` |  |
| `failing_rows` | `BIGINT` | YES | `—` |  |
| `total_rows` | `BIGINT` | YES | `—` |  |

## `audit.v_dq_score`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `table_name` | `TEXT` | YES | `—` |  |
| `rules` | `BIGINT` | YES | `—` |  |
| `rules_failing` | `BIGINT` | YES | `—` |  |
| `quality_pct` | `NUMERIC` | YES | `—` |  |

## `core.addresses`

Saved customer delivery addresses mapped to their serving dark store.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `address_id` | `INTEGER` | NO | `—` | Surrogate primary key for delivery address. |
| `customer_id` | `INTEGER` | NO | `—` | Owning customer ID. |
| `nearest_warehouse_id` | `INTEGER` | NO | `—` | Dark store assigned to serve this address within 2-3 km. |
| `label` | `CHARACTER VARYING` | NO | `'HOME'::character varying` | Address tag such as HOME, WORK, OTHER. |
| `street_line` | `CHARACTER VARYING` | NO | `—` | Building, flat, and street details. |
| `locality` | `CHARACTER VARYING` | NO | `—` | Neighborhood or area name. |
| `pincode` | `CHARACTER VARYING` | NO | `—` | Postal PIN code. |
| `latitude` | `NUMERIC` | YES | `—` | WGS84 latitude coordinate. |
| `longitude` | `NUMERIC` | YES | `—` | WGS84 longitude coordinate. |
| `is_default` | `BOOLEAN` | NO | `false` | Whether this is the customer default address. |

## `core.batches`

Manufacturing lots per SKU with manufacture and expiry dates for FEFO.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `batch_id` | `INTEGER` | NO | `—` | Surrogate primary key for batch. |
| `product_id` | `INTEGER` | NO | `—` | Product SKU belonging to this batch. |
| `batch_code` | `CHARACTER VARYING` | NO | `—` | Manufacturer lot/batch code unique within a SKU. |
| `mfg_date` | `DATE` | NO | `—` | Manufacture date printed on pack. |
| `expiry_date` | `DATE` | NO | `—` | Best-before / expiry date; must be strictly after mfg_date. |
| `unit_cost` | `NUMERIC` | NO | `—` | Landed procurement cost per unit for this batch. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when batch was registered. |

## `core.brands`

Product manufacturers and FMCG brands.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `brand_id` | `INTEGER` | NO | `—` | Surrogate primary key for brand. |
| `name` | `CHARACTER VARYING` | NO | `—` | Unique brand name. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when brand record was created. |

## `core.categories`

Self-referencing product category hierarchy (arbitrary depth).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `category_id` | `INTEGER` | NO | `—` | Surrogate primary key for category. |
| `parent_category_id` | `INTEGER` | YES | `—` | Parent category ID; NULL indicates a top-level root category. |
| `name` | `CHARACTER VARYING` | NO | `—` | Display name of the category. |
| `is_leaf` | `BOOLEAN` | NO | `true` | True when category is a leaf node eligible to hold products. |
| `is_returnable` | `BOOLEAN` | NO | `true` | Whether products in this category can be returned after delivery. |
| `return_window_days` | `SMALLINT` | NO | `7` | Allowed days after delivery for customer returns. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when category record was created. |

## `core.customers`

Registered NexStock quick-commerce customers.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `customer_id` | `INTEGER` | NO | `—` | Surrogate primary key for customer. |
| `full_name` | `CHARACTER VARYING` | NO | `—` | Customer full name. |
| `phone` | `CHARACTER VARYING` | NO | `—` | Unique primary mobile number. |
| `email` | `CHARACTER VARYING` | YES | `—` | Optional unique email address. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Account registration timestamp. |
| `city` | `TEXT` | YES | `—` |  |

## `core.delivery_riders`

Last-mile delivery riders attached to dark stores.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `rider_id` | `INTEGER` | NO | `—` | Surrogate primary key for delivery rider. |
| `warehouse_id` | `INTEGER` | NO | `—` | Home dark store for rider dispatch. |
| `full_name` | `CHARACTER VARYING` | NO | `—` | Rider full name. |
| `phone` | `CHARACTER VARYING` | NO | `—` | Unique contact phone number. |
| `vehicle_type` | `CHARACTER VARYING` | NO | `'EV_SCOOTER'::character varying` | Last-mile vehicle class. |
| `is_available` | `BOOLEAN` | NO | `true` | Whether rider is available for dispatch. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when rider record was created. |

## `core.employees`

Internal warehouse staff (store managers, pickers, receivers, admins).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `employee_id` | `INTEGER` | NO | `—` | Surrogate primary key for employee. |
| `warehouse_id` | `INTEGER` | NO | `—` | Assigned warehouse or dark store. |
| `full_name` | `CHARACTER VARYING` | NO | `—` | Employee full name. |
| `role` | `CHARACTER VARYING` | NO | `—` | Operational role used for workflow tracking and RLS. |
| `db_username` | `CHARACTER VARYING` | YES | `—` | Optional PostgreSQL login role name mapped for Row-Level Security. |
| `is_active` | `BOOLEAN` | NO | `true` | Whether employee is currently employed. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when employee record was created. |

## `core.grn_items`

Batch-level accepted and rejected quantities per GRN delivery.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `grn_item_id` | `BIGINT` | NO | `—` | Surrogate primary key for GRN line item. |
| `grn_id` | `BIGINT` | NO | `—` | Parent GRN header ID. |
| `po_item_id` | `BIGINT` | NO | `—` | Linked purchase order line item. |
| `batch_id` | `INTEGER` | NO | `—` | Batch created or received for this delivery line. |
| `received_qty` | `INTEGER` | NO | `—` | Accepted units booked into inventory. |
| `rejected_qty` | `INTEGER` | NO | `0` | Damaged or short-dated units rejected at dock. |
| `unit_cost` | `NUMERIC` | NO | `—` | Actual billed unit cost on receipt. |

## `core.grns`

Goods Received Notes created when physical supplier deliveries arrive.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `grn_id` | `BIGINT` | NO | `—` | Surrogate primary key for GRN. |
| `grn_number` | `CHARACTER VARYING` | NO | `—` | Unique GRN document number. |
| `po_id` | `BIGINT` | NO | `—` | Purchase order against which goods were received. |
| `warehouse_id` | `INTEGER` | NO | `—` | Warehouse receiving the shipment. |
| `received_by` | `INTEGER` | NO | `—` | Employee ID verifying physical receipt. |
| `supplier_invoice_no` | `CHARACTER VARYING` | NO | `—` | Supplier challan or tax invoice reference. |
| `received_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp of physical receipt. |

## `core.order_items`

Batch-allocated order line items with price and MRP snapshotted at checkout.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `order_item_id` | `BIGINT` | NO | `—` | Surrogate primary key for order line item. |
| `order_id` | `BIGINT` | NO | `—` | Parent customer order ID. |
| `product_id` | `INTEGER` | NO | `—` | Purchased SKU. |
| `batch_id` | `INTEGER` | NO | `—` | Specific batch allocated by FEFO. |
| `quantity` | `INTEGER` | NO | `—` | Units purchased. |
| `unit_price` | `NUMERIC` | NO | `—` | Snapshotted selling price per unit; must not exceed unit_mrp. |
| `unit_mrp` | `NUMERIC` | NO | `—` | Snapshotted MRP per unit at time of purchase. |

## `core.orders`

Customer quick-commerce orders fulfilled from a dark store.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `order_id` | `BIGINT` | NO | `—` | Surrogate primary key for customer order. |
| `order_number` | `CHARACTER VARYING` | NO | `—` | Unique customer-facing order code. |
| `customer_id` | `INTEGER` | NO | `—` | Customer who placed the order. |
| `address_id` | `INTEGER` | NO | `—` | Delivery address selected at checkout. |
| `warehouse_id` | `INTEGER` | NO | `—` | Fulfilling dark store ID. |
| `picker_id` | `INTEGER` | YES | `—` | Dark store picker assigned to collect items. |
| `rider_id` | `INTEGER` | YES | `—` | Delivery rider assigned for last-mile drop. |
| `status` | `CHARACTER VARYING` | NO | `'PLACED'::character varying` | Order lifecycle state: PLACED -> PACKED -> OUT_FOR_DELIVERY -> DELIVERED or CANCELLED. |
| `cancellation_reason` | `CHARACTER VARYING` | YES | `—` | Reason when status is CANCELLED (e.g., OUT_OF_STOCK, CUSTOMER_CANCELLED). |
| `total_amount` | `NUMERIC` | NO | `0.00` | Order grand total in INR. |
| `placed_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when order was placed. |
| `delivered_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` | Timestamp when order was delivered to customer. |

## `core.payments`

Payment attempts and settlements linked to customer orders.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `payment_id` | `BIGINT` | NO | `—` | Surrogate primary key for payment transaction. |
| `order_id` | `BIGINT` | NO | `—` | Associated customer order ID. |
| `payment_method` | `CHARACTER VARYING` | NO | `—` | Payment instrument used (UPI, CARD, COD, WALLET). |
| `payment_status` | `CHARACTER VARYING` | NO | `—` | Settlement status. |
| `amount` | `NUMERIC` | NO | `—` | Payment amount in INR. |
| `gateway_txn_id` | `CHARACTER VARYING` | YES | `—` | Unique external gateway transaction ID (NULL for COD pending). |
| `paid_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp of payment event. |

## `core.product_bundles`

Bill of Materials mapping combo bundle SKUs to component SKUs (supports nested bundles).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `bundle_id` | `INTEGER` | NO | `—` | Parent bundle product SKU. |
| `component_id` | `INTEGER` | NO | `—` | Child component SKU or sub-bundle SKU. |
| `quantity` | `INTEGER` | NO | `—` | Units of component_id required per 1 unit of bundle_id. |

## `core.product_prices`

SCD Type 2 historical selling prices and MRP per product.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `price_id` | `BIGINT` | NO | `—` | Surrogate primary key for price history row. |
| `product_id` | `INTEGER` | NO | `—` | Product whose price changed. |
| `selling_price` | `NUMERIC` | NO | `—` | Historical selling price during [valid_from, valid_to). |
| `mrp` | `NUMERIC` | NO | `—` | MRP effective during [valid_from, valid_to). |
| `valid_from` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Inclusive start timestamp of this price version. |
| `valid_to` | `TIMESTAMP WITH TIME ZONE` | YES | `—` | Exclusive end timestamp; NULL when current. |
| `is_current` | `BOOLEAN` | NO | `true` | True for the single currently active price version per product. |

## `core.products`

Sellable SKUs stocked across NexStock warehouses and dark stores.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `product_id` | `INTEGER` | NO | `—` | Surrogate primary key for product SKU. |
| `sku` | `CHARACTER VARYING` | NO | `—` | Unique stock keeping unit identifier. |
| `name` | `CHARACTER VARYING` | NO | `—` | Customer-facing product title including pack size. |
| `category_id` | `INTEGER` | NO | `—` | Leaf category reference. |
| `brand_id` | `INTEGER` | NO | `—` | Brand reference. |
| `unit_of_measure` | `CHARACTER VARYING` | NO | `'1pc'::character varying` | Pack unit or weight (e.g., 500ml, 1kg, 6pcs). |
| `reorder_level` | `INTEGER` | NO | `20` | Minimum store stock threshold before triggering a reorder alert. |
| `is_active` | `BOOLEAN` | NO | `true` | Whether SKU is currently active for sale. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when product was created. |
| `updated_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp of last product attribute update. |
| `description` | `TEXT` | YES | `—` | Rich product description indexed for full-text search. |
| `attributes` | `JSONB` | NO | `'{}'::jsonb` | Structured JSONB pack metadata (pack_size, veg, organic, allergens). |
| `tags` | `ARRAY` | NO | `'{}'::text[]` | Searchable marketing and dietary tags array. |
| `search_vector` | `TSVECTOR` | YES | `—` | Generated weighted tsvector combining product name (A) and description (B). |

## `core.purchase_order_items`

Line items on a purchase order; enforces 5% over-receipt tolerance.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `po_item_id` | `BIGINT` | NO | `—` | Surrogate primary key for PO line item. |
| `po_id` | `BIGINT` | NO | `—` | Parent purchase order ID. |
| `product_id` | `INTEGER` | NO | `—` | Ordered product SKU. |
| `ordered_qty` | `INTEGER` | NO | `—` | Units ordered from supplier. |
| `received_qty` | `INTEGER` | NO | `0` | Cumulative accepted units received; capped at 105% of ordered_qty. |
| `unit_cost` | `NUMERIC` | NO | `—` | Contracted unit cost at time of PO. |

## `core.purchase_orders`

Purchase orders placed with suppliers for warehouse replenishment.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `po_id` | `BIGINT` | NO | `—` | Surrogate primary key for purchase order. |
| `po_number` | `CHARACTER VARYING` | NO | `—` | Unique human-readable PO number. |
| `supplier_id` | `INTEGER` | NO | `—` | Supplier fulfilling this PO. |
| `warehouse_id` | `INTEGER` | NO | `—` | Receiving warehouse ID (usually central warehouse). |
| `created_by` | `INTEGER` | NO | `—` | Employee ID who raised the PO. |
| `status` | `CHARACTER VARYING` | NO | `'DRAFT'::character varying` | Workflow state: DRAFT -> APPROVED -> PARTIALLY_RECEIVED -> RECEIVED or CANCELLED. |
| `expected_delivery_date` | `DATE` | NO | `—` | Promised supplier delivery date. |
| `ordered_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when PO was created. |

## `core.reorder_alerts`

Low-stock alerts generated when warehouse stock drops below product reorder_level.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `alert_id` | `BIGINT` | NO | `—` | Surrogate primary key for reorder alert. |
| `warehouse_id` | `INTEGER` | NO | `—` | Store or warehouse below threshold. |
| `product_id` | `INTEGER` | NO | `—` | Product SKU below threshold. |
| `available_qty` | `INTEGER` | NO | `—` | Available stock when alert triggered. |
| `reorder_level` | `INTEGER` | NO | `—` | Threshold configured on product. |
| `status` | `CHARACTER VARYING` | NO | `'OPEN'::character varying` | Alert lifecycle state. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when alert opened. |
| `resolved_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` | Timestamp when replenishment resolved the alert. |

## `core.return_items`

Line-level returned quantities and refund amounts for partial or full returns.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `return_item_id` | `BIGINT` | NO | `—` | Surrogate primary key for return line item. |
| `return_id` | `BIGINT` | NO | `—` | Parent return request ID. |
| `order_item_id` | `BIGINT` | NO | `—` | Original order line item returned. |
| `quantity` | `INTEGER` | NO | `—` | Units returned. |
| `reason` | `CHARACTER VARYING` | NO | `—` | Customer return reason. |
| `refund_amount` | `NUMERIC` | NO | `—` | INR amount refunded for this line. |

## `core.returns`

Customer return requests tied to delivered orders.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `return_id` | `BIGINT` | NO | `—` | Surrogate primary key for return header. |
| `return_number` | `CHARACTER VARYING` | NO | `—` | Unique return ticket number. |
| `order_id` | `BIGINT` | NO | `—` | Original order being returned. |
| `status` | `CHARACTER VARYING` | NO | `'REQUESTED'::character varying` | Return approval and refund status. |
| `requested_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when customer initiated return. |
| `processed_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` | Timestamp when return was approved/rejected/refunded. |

## `core.stock_levels`

Current non-negative stock balance per warehouse, product, and batch derived from stock_movements.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `warehouse_id` | `INTEGER` | NO | `—` | Warehouse or dark store holding the stock. |
| `product_id` | `INTEGER` | NO | `—` | Product SKU. |
| `batch_id` | `INTEGER` | NO | `—` | Batch ID matching product_id. |
| `quantity` | `INTEGER` | NO | `0` | Total physical units on hand; never negative. |
| `reserved_quantity` | `INTEGER` | NO | `0` | Units allocated to active placed/packed orders. |
| `updated_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp of last balance update. |

## `core.stock_movements`

Append-only inventory movement ledger partitioned monthly by moved_at.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `movement_id` | `BIGINT` | NO | `—` | Surrogate identity key (composite PK with moved_at). |
| `warehouse_id` | `INTEGER` | NO | `—` | Facility where inventory changed. |
| `product_id` | `INTEGER` | NO | `—` | Product SKU moved. |
| `batch_id` | `INTEGER` | NO | `—` | Batch ID moved. |
| `movement_type` | `core.movement_type` | NO | `—` | Fixed enum classifying inbound, outbound, or adjustment flow. |
| `quantity` | `INTEGER` | NO | `—` | Signed unit delta: positive for inbound, negative for outbound. |
| `reference_type` | `CHARACTER VARYING` | YES | `—` | Source document type (GRN, ORDER, TRANSFER, WASTAGE, RETURN, ADJUSTMENT). |
| `reference_id` | `BIGINT` | YES | `—` | Primary key of the originating operational document. |
| `performed_by` | `INTEGER` | YES | `—` | Employee who executed or authorized the movement. |
| `notes` | `TEXT` | YES | `—` | Optional operational remarks. |
| `moved_at` | `TIMESTAMP WITH TIME ZONE` | NO | `—` | Event timestamp and monthly range partition key. |

## `core.stock_transfer_items`

Batch-level SKU quantities included in a stock transfer.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `transfer_item_id` | `BIGINT` | NO | `—` | Surrogate primary key for transfer line item. |
| `transfer_id` | `BIGINT` | NO | `—` | Parent transfer header ID. |
| `product_id` | `INTEGER` | NO | `—` | Transferred SKU. |
| `batch_id` | `INTEGER` | NO | `—` | Specific batch transferred. |
| `quantity` | `INTEGER` | NO | `—` | Positive units transferred. |

## `core.stock_transfers`

Inter-warehouse stock transfer headers (Central Warehouse -> Dark Store).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `transfer_id` | `BIGINT` | NO | `—` | Surrogate primary key for stock transfer. |
| `transfer_number` | `CHARACTER VARYING` | NO | `—` | Unique transfer manifest number. |
| `from_warehouse_id` | `INTEGER` | NO | `—` | Source warehouse dispatching stock. |
| `to_warehouse_id` | `INTEGER` | NO | `—` | Destination warehouse receiving stock. |
| `initiated_by` | `INTEGER` | NO | `—` | Employee who created the transfer. |
| `status` | `CHARACTER VARYING` | NO | `'INITIATED'::character varying` | Transfer workflow state. |
| `shipped_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when transfer left source facility. |
| `received_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` | Timestamp when transfer was acknowledged at destination. |

## `core.supplier_history`

SCD Type 2 audit history of supplier name, city, payment terms, and active flag.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `history_id` | `BIGINT` | NO | `—` |  |
| `supplier_id` | `INTEGER` | NO | `—` |  |
| `name` | `TEXT` | NO | `—` |  |
| `city` | `TEXT` | YES | `—` |  |
| `payment_terms_days` | `INTEGER` | NO | `15` |  |
| `is_active` | `BOOLEAN` | NO | `—` |  |
| `valid_from` | `TIMESTAMP WITH TIME ZONE` | NO | `—` |  |
| `valid_to` | `TIMESTAMP WITH TIME ZONE` | YES | `—` |  |

## `core.supplier_products`

SCD Type 2 contract cost and MOQ history per supplier and SKU.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `supplier_product_id` | `BIGINT` | NO | `—` | Surrogate primary key for supplier-product contract. |
| `supplier_id` | `INTEGER` | NO | `—` | Supplier reference. |
| `product_id` | `INTEGER` | NO | `—` | Product SKU reference. |
| `contract_cost` | `NUMERIC` | NO | `—` | Agreed unit purchase cost in INR. |
| `min_order_qty` | `INTEGER` | NO | `1` | Minimum order quantity per PO line. |
| `valid_from` | `DATE` | NO | `CURRENT_DATE` | Inclusive contract start date. |
| `valid_to` | `DATE` | YES | `—` | Exclusive contract end date; NULL when active. |
| `is_current` | `BOOLEAN` | NO | `true` | True for the active contract price. |

## `core.suppliers`

Vendors supplying inventory to NexStock central warehouse.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `supplier_id` | `INTEGER` | NO | `—` | Surrogate primary key for supplier. |
| `supplier_code` | `CHARACTER VARYING` | NO | `—` | Unique business code for supplier. |
| `name` | `CHARACTER VARYING` | NO | `—` | Registered legal or trade name of supplier. |
| `gstin` | `CHARACTER VARYING` | NO | `—` | Unique 15-character GST Identification Number. |
| `lead_time_days` | `SMALLINT` | NO | `2` | Contracted delivery lead time in days. |
| `is_active` | `BOOLEAN` | NO | `true` | Whether supplier is active for new purchase orders. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when supplier record was created. |
| `city` | `TEXT` | YES | `—` |  |
| `payment_terms_days` | `INTEGER` | NO | `15` |  |
| `updated_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` |  |

## `core.user_warehouse_access`
| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `db_user` | `NAME` | NO | `—` |  |
| `warehouse_id` | `INTEGER` | NO | `—` |  |

## `core.v_active_stores`

Updatable view of active facilities; WITH CHECK OPTION rejects inserting or updating is_active = FALSE.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `warehouse_id` | `INTEGER` | YES | `—` |  |
| `warehouse_code` | `CHARACTER VARYING` | YES | `—` |  |
| `name` | `CHARACTER VARYING` | YES | `—` |  |
| `warehouse_type` | `CHARACTER VARYING` | YES | `—` |  |
| `city` | `CHARACTER VARYING` | YES | `—` |  |
| `locality` | `CHARACTER VARYING` | YES | `—` |  |
| `is_active` | `BOOLEAN` | YES | `—` |  |

## `core.v_category_paths`

Leaf category IDs mapped to full breadcrumb paths (e.g. Beverages > Tea & Coffee > Leaf & Dust Tea - Regular).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `category_id` | `INTEGER` | YES | `—` |  |
| `path` | `TEXT` | YES | `—` |  |

## `core.v_current_stock`

Live total and available stock per warehouse and product summed across batches (Q1).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `warehouse_id` | `INTEGER` | YES | `—` |  |
| `warehouse_code` | `CHARACTER VARYING` | YES | `—` |  |
| `store_name` | `CHARACTER VARYING` | YES | `—` |  |
| `city` | `CHARACTER VARYING` | YES | `—` |  |
| `product_id` | `INTEGER` | YES | `—` |  |
| `sku` | `CHARACTER VARYING` | YES | `—` |  |
| `product_name` | `CHARACTER VARYING` | YES | `—` |  |
| `total_quantity` | `BIGINT` | YES | `—` |  |
| `reserved_quantity` | `BIGINT` | YES | `—` |  |
| `available_quantity` | `BIGINT` | YES | `—` |  |

## `core.v_expiring_batches`

Stocked batches expiring within 7 days or already expired (Q3).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `warehouse_id` | `INTEGER` | YES | `—` |  |
| `warehouse_code` | `CHARACTER VARYING` | YES | `—` |  |
| `store_name` | `CHARACTER VARYING` | YES | `—` |  |
| `product_id` | `INTEGER` | YES | `—` |  |
| `sku` | `CHARACTER VARYING` | YES | `—` |  |
| `product_name` | `CHARACTER VARYING` | YES | `—` |  |
| `batch_id` | `INTEGER` | YES | `—` |  |
| `batch_code` | `CHARACTER VARYING` | YES | `—` |  |
| `expiry_date` | `DATE` | YES | `—` |  |
| `days_until_expiry` | `INTEGER` | YES | `—` |  |
| `units_on_hand` | `INTEGER` | YES | `—` |  |
| `cost_value_at_risk` | `NUMERIC` | YES | `—` |  |

## `core.v_order_summary`

Order header joined with customer, dark store, and item count summary.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `order_id` | `BIGINT` | YES | `—` |  |
| `order_number` | `CHARACTER VARYING` | YES | `—` |  |
| `status` | `CHARACTER VARYING` | YES | `—` |  |
| `placed_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` |  |
| `delivered_at` | `TIMESTAMP WITH TIME ZONE` | YES | `—` |  |
| `total_amount` | `NUMERIC` | YES | `—` |  |
| `customer_id` | `INTEGER` | YES | `—` |  |
| `customer_name` | `CHARACTER VARYING` | YES | `—` |  |
| `customer_phone` | `CHARACTER VARYING` | YES | `—` |  |
| `warehouse_id` | `INTEGER` | YES | `—` |  |
| `warehouse_code` | `CHARACTER VARYING` | YES | `—` |  |
| `store_name` | `CHARACTER VARYING` | YES | `—` |  |
| `city` | `CHARACTER VARYING` | YES | `—` |  |
| `line_count` | `BIGINT` | YES | `—` |  |
| `total_units` | `BIGINT` | YES | `—` |  |

## `core.v_reorder_alerts`

Dark-store SKUs whose current available stock is strictly below reorder_level (Q2).

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `warehouse_id` | `INTEGER` | YES | `—` |  |
| `warehouse_code` | `CHARACTER VARYING` | YES | `—` |  |
| `store_name` | `CHARACTER VARYING` | YES | `—` |  |
| `city` | `CHARACTER VARYING` | YES | `—` |  |
| `product_id` | `INTEGER` | YES | `—` |  |
| `sku` | `CHARACTER VARYING` | YES | `—` |  |
| `product_name` | `CHARACTER VARYING` | YES | `—` |  |
| `available_quantity` | `BIGINT` | YES | `—` |  |
| `reorder_level` | `INTEGER` | YES | `—` |  |

## `core.warehouses`

Central fulfillment center and hyperlocal quick-commerce dark stores.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `warehouse_id` | `INTEGER` | NO | `—` | Surrogate primary key for warehouse or dark store. |
| `warehouse_code` | `CHARACTER VARYING` | NO | `—` | Unique store/hub code (e.g., CW-MUM-01, DS-MUM-01). |
| `name` | `CHARACTER VARYING` | NO | `—` | Human-readable store or warehouse name. |
| `warehouse_type` | `CHARACTER VARYING` | NO | `—` | CENTRAL hub or DARK_STORE micro-fulfillment center. |
| `city` | `CHARACTER VARYING` | NO | `—` | Metropolitan city where facility operates. |
| `locality` | `CHARACTER VARYING` | NO | `—` | Neighborhood served by the facility. |
| `service_radius_km` | `NUMERIC` | NO | `3.0` | Delivery catchment radius in kilometers. |
| `is_active` | `BOOLEAN` | NO | `true` | Whether facility is operational. |
| `created_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when warehouse record was created. |

## `core.wastage_records`

Inventory shrinkage write-offs due to expiry, near-expiry quarantine, damage, or theft.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `wastage_id` | `BIGINT` | NO | `—` | Surrogate primary key for wastage record. |
| `warehouse_id` | `INTEGER` | NO | `—` | Facility incurring the shrinkage. |
| `product_id` | `INTEGER` | NO | `—` | Wasted product SKU. |
| `batch_id` | `INTEGER` | NO | `—` | Batch written off. |
| `quantity` | `INTEGER` | NO | `—` | Positive unit count written off (matches negative WASTAGE ledger entry). |
| `reason` | `CHARACTER VARYING` | NO | `—` | Shrinkage category. |
| `unit_cost_loss` | `NUMERIC` | NO | `—` | Cost per unit at write-off time. |
| `recorded_by` | `INTEGER` | NO | `—` | Employee logging the wastage. |
| `recorded_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` | Timestamp when wastage was recorded. |

## `staging.products_clean`

Typed and validated staging rows with accumulated per-row rejection reasons.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `run_id` | `BIGINT` | NO | `—` |  |
| `row_num` | `BIGINT` | NO | `—` |  |
| `sku` | `TEXT` | YES | `—` |  |
| `name` | `TEXT` | YES | `—` |  |
| `brand_id` | `INTEGER` | YES | `—` |  |
| `category_id` | `INTEGER` | YES | `—` |  |
| `mrp` | `NUMERIC` | YES | `—` |  |
| `selling_price` | `NUMERIC` | YES | `—` |  |
| `reorder_level` | `INTEGER` | YES | `—` |  |
| `reject_reason` | `TEXT` | YES | `—` |  |

## `staging.products_raw`

All-TEXT landing table for raw product CSV feeds so malformed values never abort ingestion.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `row_num` | `BIGINT` | NO | `—` |  |
| `run_id` | `BIGINT` | NO | `—` |  |
| `sku` | `TEXT` | YES | `—` |  |
| `name` | `TEXT` | YES | `—` |  |
| `brand` | `TEXT` | YES | `—` |  |
| `category_path` | `TEXT` | YES | `—` |  |
| `mrp` | `TEXT` | YES | `—` |  |
| `selling_price` | `TEXT` | YES | `—` |  |
| `reorder_level` | `TEXT` | YES | `—` |  |

## `staging.stg_orders`

Unconstrained landing table for raw order CSV feeds.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `ingest_batch_id` | `CHARACTER VARYING` | NO | `—` |  |
| `order_number` | `TEXT` | YES | `—` |  |
| `customer_phone` | `TEXT` | YES | `—` |  |
| `warehouse_code` | `TEXT` | YES | `—` |  |
| `sku` | `TEXT` | YES | `—` |  |
| `quantity` | `TEXT` | YES | `—` |  |
| `unit_price` | `TEXT` | YES | `—` |  |
| `placed_at` | `TEXT` | YES | `—` |  |
| `loaded_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` |  |

## `staging.stg_products`

Unconstrained landing table for raw product CSV feeds.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `ingest_batch_id` | `CHARACTER VARYING` | NO | `—` |  |
| `sku` | `TEXT` | YES | `—` |  |
| `name` | `TEXT` | YES | `—` |  |
| `category_path` | `TEXT` | YES | `—` |  |
| `brand_name` | `TEXT` | YES | `—` |  |
| `unit_of_measure` | `TEXT` | YES | `—` |  |
| `mrp` | `TEXT` | YES | `—` |  |
| `selling_price` | `TEXT` | YES | `—` |  |
| `reorder_level` | `TEXT` | YES | `—` |  |
| `loaded_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` |  |

## `staging.stg_stock_movements`

Unconstrained landing table for raw inventory adjustment feeds.

| Column | Type | Nullable | Default | Description |
| --- | --- | --- | --- | --- |
| `ingest_batch_id` | `CHARACTER VARYING` | NO | `—` |  |
| `warehouse_code` | `TEXT` | YES | `—` |  |
| `sku` | `TEXT` | YES | `—` |  |
| `batch_code` | `TEXT` | YES | `—` |  |
| `movement_type` | `TEXT` | YES | `—` |  |
| `quantity` | `TEXT` | YES | `—` |  |
| `moved_at` | `TEXT` | YES | `—` |  |
| `loaded_at` | `TIMESTAMP WITH TIME ZONE` | NO | `now()` |  |
