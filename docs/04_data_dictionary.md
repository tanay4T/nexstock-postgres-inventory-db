# Day 3: Physical Design & Data Dictionary v1

## 1. Naming & Physical Design Conventions

| Element | Convention | Example |
| --- | --- | --- |
| Schemas | Lowercase singular | `core`, `staging`, `audit`, `analytics` |
| Tables | Lowercase `snake_case`, plural | `purchase_orders`, `stock_movements` |
| Primary Keys | `<singular_entity>_id` (`BIGINT GENERATED ALWAYS AS IDENTITY`) | `product_id`, `order_id` |
| Foreign Keys | `fk_<child_table>_<parent_table>` | `fk_orders_customers` |
| Unique Constraints | `uq_<table>_<columns>` | `uq_products_sku` |
| Check Constraints | `chk_<table>_<rule>` | `chk_batches_expiry_after_mfg` |
| Indexes | `idx_<table>_<columns>` (or `uidx_` for unique partial indexes) | `idx_orders_warehouse_status` |

### PostgreSQL 16 Data Type Standards

| Domain | Type | Rationale |
| --- | --- | --- |
| Surrogate PKs | `BIGINT GENERATED ALWAYS AS IDENTITY` | Compact 8-byte sequential key, B-tree friendly, avoids UUID index fragmentation (see ADR-005) |
| Money / Prices | `NUMERIC(12,2)` | Exact base-10 arithmetic; never `FLOAT`/`DOUBLE PRECISION` |
| Quantities | `INTEGER` | Discrete unit counts; constrained via `CHECK (qty > 0)` or `>= 0` |
| Timestamps | `TIMESTAMPTZ` | Always timezone-aware UTC storage |
| Calendar Dates | `DATE` | `mfg_date`, `expiry_date`, `expected_delivery_date` |
| Codes / Enums | `VARCHAR(N)` + `CHECK` | Avoids `ALTER TYPE` lock issues during schema evolution (see ADR-006) |
| Semi-structured | `JSONB` | `audit_log` payloads and `rejected_rows.raw_payload` |

---

## 2. Partitioning Plan (`core.stock_movements`)

- **Strategy:** `PARTITION BY RANGE (created_at)` — monthly child partitions (e.g., `stock_movements_2026_01` ... `stock_movements_2026_12` + `stock_movements_default`).
- **Primary Key:** `(movement_id, created_at)` (PostgreSQL requires the partition key to be part of every `PRIMARY KEY` and `UNIQUE` constraint on a partitioned table).
- **Target Volume:** ~1,000,000 rows over 12 months (~83k rows/month per partition).
- **Benefit:** Queries filtering by `created_at` achieve partition pruning; archiving or dropping old months is an instant `DETACH PARTITION` metadata operation.

---

## 3. Data Dictionary v1 (`core` Schema)

### 3.1 Catalogue

#### `core.categories`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `category_id` | `BIGINT` | NO | Identity | `PK` |
| `parent_category_id` | `BIGINT` | YES | `NULL` | `FK -> core.categories(category_id)` (NULL = root) |
| `category_name` | `VARCHAR(100)` | NO | — | `UQ (parent_category_id, category_name)` |
| `is_leaf` | `BOOLEAN` | NO | `TRUE` | Only leaf categories may hold products |
| `is_returnable` | `BOOLEAN` | NO | `TRUE` | Business rule #14 |
| `return_window_days` | `SMALLINT` | NO | `7` | `CHECK (return_window_days >= 0)` |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.brands`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `brand_id` | `BIGINT` | NO | Identity | `PK` |
| `brand_name` | `VARCHAR(100)` | NO | — | `UQ` |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.products`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `product_id` | `BIGINT` | NO | Identity | `PK` |
| `sku` | `VARCHAR(40)` | NO | — | `UQ` |
| `product_name` | `VARCHAR(200)` | NO | — | |
| `category_id` | `BIGINT` | NO | — | `FK -> core.categories(category_id)` (trigger enforces `is_leaf = TRUE`) |
| `brand_id` | `BIGINT` | NO | — | `FK -> core.brands(brand_id)` |
| `unit_of_measure` | `VARCHAR(30)` | NO | — | e.g., `500ml`, `1kg`, `6pcs` |
| `mrp` | `NUMERIC(12,2)` | NO | — | `CHECK (mrp > 0)` |
| `reorder_level` | `INTEGER` | NO | `20` | `CHECK (reorder_level >= 0)` |
| `is_active` | `BOOLEAN` | NO | `TRUE` | |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | |
| `updated_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.product_prices` (SCD Type 2)
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `price_id` | `BIGINT` | NO | Identity | `PK` |
| `product_id` | `BIGINT` | NO | — | `FK -> core.products(product_id)` |
| `selling_price` | `NUMERIC(12,2)` | NO | — | `CHECK (selling_price > 0)` (trigger checks `<= products.mrp`) |
| `valid_from` | `TIMESTAMPTZ` | NO | `now()` | |
| `valid_to` | `TIMESTAMPTZ` | YES | `NULL` | `CHECK (valid_to IS NULL OR valid_to > valid_from)` |
| `is_current` | `BOOLEAN` | NO | `TRUE` | `uidx`: only 1 `is_current = TRUE` per `product_id`; `EXCLUDE USING gist` prevents overlapping windows |

---

### 3.2 Locations & Staff

#### `core.warehouses`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `warehouse_id` | `BIGINT` | NO | Identity | `PK` |
| `warehouse_code` | `VARCHAR(30)` | NO | — | `UQ` (e.g., `CW-MUM-01`, `DS-MUM-01`) |
| `warehouse_name` | `VARCHAR(120)` | NO | — | |
| `warehouse_type` | `VARCHAR(20)` | NO | — | `CHECK (warehouse_type IN ('CENTRAL', 'DARK_STORE'))` |
| `city` | `VARCHAR(80)` | NO | — | |
| `locality` | `VARCHAR(100)` | NO | — | |
| `service_radius_km` | `NUMERIC(4,1)` | NO | `3.0` | `CHECK (service_radius_km > 0)` |
| `is_active` | `BOOLEAN` | NO | `TRUE` | |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.employees`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `employee_id` | `BIGINT` | NO | Identity | `PK` |
| `warehouse_id` | `BIGINT` | NO | — | `FK -> core.warehouses(warehouse_id)` |
| `full_name` | `VARCHAR(120)` | NO | — | |
| `role` | `VARCHAR(30)` | NO | — | `CHECK (role IN ('STORE_MANAGER', 'PICKER', 'RECEIVER', 'ADMIN'))` |
| `db_username` | `VARCHAR(63)` | YES | `NULL` | `UQ`; maps PostgreSQL session `current_user` for RLS |
| `is_active` | `BOOLEAN` | NO | `TRUE` | |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.delivery_riders`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `rider_id` | `BIGINT` | NO | Identity | `PK` |
| `warehouse_id` | `BIGINT` | NO | — | `FK -> core.warehouses(warehouse_id)` |
| `full_name` | `VARCHAR(120)` | NO | — | |
| `phone` | `VARCHAR(20)` | NO | — | `UQ` |
| `vehicle_type` | `VARCHAR(20)` | NO | `'EV_SCOOTER'` | `CHECK (vehicle_type IN ('BICYCLE', 'EV_SCOOTER', 'MOTORCYCLE'))` |
| `is_available` | `BOOLEAN` | NO | `TRUE` | |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | |

---

### 3.3 Supply Chain

#### `core.suppliers`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `supplier_id` | `BIGINT` | NO | Identity | `PK` |
| `supplier_code` | `VARCHAR(30)` | NO | — | `UQ` |
| `supplier_name` | `VARCHAR(150)` | NO | — | |
| `gstin` | `VARCHAR(15)` | NO | — | `UQ` |
| `lead_time_days` | `SMALLINT` | NO | `2` | `CHECK (lead_time_days >= 0)` |
| `is_active` | `BOOLEAN` | NO | `TRUE` | |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.supplier_products` (SCD Type 2 cost history)
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `supplier_product_id` | `BIGINT` | NO | Identity | `PK` |
| `supplier_id` | `BIGINT` | NO | — | `FK -> core.suppliers(supplier_id)` |
| `product_id` | `BIGINT` | NO | — | `FK -> core.products(product_id)` |
| `contract_cost` | `NUMERIC(12,2)` | NO | — | `CHECK (contract_cost > 0)` |
| `min_order_qty` | `INTEGER` | NO | `1` | `CHECK (min_order_qty > 0)` |
| `valid_from` | `DATE` | NO | `CURRENT_DATE` | |
| `valid_to` | `DATE` | YES | `NULL` | `CHECK (valid_to IS NULL OR valid_to > valid_from)` |
| `is_current` | `BOOLEAN` | NO | `TRUE` | `uidx`: only 1 `is_current = TRUE` per `(supplier_id, product_id)` |

#### `core.purchase_orders`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `po_id` | `BIGINT` | NO | Identity | `PK` |
| `po_number` | `VARCHAR(40)` | NO | — | `UQ` |
| `supplier_id` | `BIGINT` | NO | — | `FK -> core.suppliers(supplier_id)` |
| `warehouse_id` | `BIGINT` | NO | — | `FK -> core.warehouses(warehouse_id)` |
| `created_by` | `BIGINT` | NO | — | `FK -> core.employees(employee_id)` |
| `status` | `VARCHAR(25)` | NO | `'DRAFT'` | `CHECK (status IN ('DRAFT','APPROVED','PARTIALLY_RECEIVED','RECEIVED','CANCELLED'))` |
| `expected_delivery_date` | `DATE` | NO | — | |
| `ordered_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.purchase_order_items`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `po_item_id` | `BIGINT` | NO | Identity | `PK` |
| `po_id` | `BIGINT` | NO | — | `FK -> core.purchase_orders(po_id)` |
| `product_id` | `BIGINT` | NO | — | `FK -> core.products(product_id)` |
| `ordered_qty` | `INTEGER` | NO | — | `CHECK (ordered_qty > 0)` |
| `received_qty` | `INTEGER` | NO | `0` | `CHECK (received_qty >= 0 AND received_qty <= CEIL(ordered_qty * 1.05))` (Rule #11) |
| `unit_cost` | `NUMERIC(12,2)` | NO | — | `CHECK (unit_cost > 0)` |
| — | — | — | — | `UQ (po_id, product_id)` |

#### `core.grns`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `grn_id` | `BIGINT` | NO | Identity | `PK` |
| `grn_number` | `VARCHAR(40)` | NO | — | `UQ` |
| `po_id` | `BIGINT` | NO | — | `FK -> core.purchase_orders(po_id)` |
| `warehouse_id` | `BIGINT` | NO | — | `FK -> core.warehouses(warehouse_id)` |
| `received_by` | `BIGINT` | NO | — | `FK -> core.employees(employee_id)` |
| `supplier_invoice_no` | `VARCHAR(60)` | NO | — | |
| `received_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.grn_items`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `grn_item_id` | `BIGINT` | NO | Identity | `PK` |
| `grn_id` | `BIGINT` | NO | — | `FK -> core.grns(grn_id)` |
| `po_item_id` | `BIGINT` | NO | — | `FK -> core.purchase_order_items(po_item_id)` |
| `batch_id` | `BIGINT` | NO | — | `FK -> core.batches(batch_id)` |
| `received_qty` | `INTEGER` | NO | — | `CHECK (received_qty > 0)` |
| `rejected_qty` | `INTEGER` | NO | `0` | `CHECK (rejected_qty >= 0)` |
| `unit_cost` | `NUMERIC(12,2)` | NO | — | `CHECK (unit_cost > 0)` |

---

### 3.4 Inventory & Stock Ledger

#### `core.batches`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `batch_id` | `BIGINT` | NO | Identity | `PK` |
| `product_id` | `BIGINT` | NO | — | `FK -> core.products(product_id)` |
| `batch_code` | `VARCHAR(50)` | NO | — | `UQ (product_id, batch_code)` |
| `mfg_date` | `DATE` | NO | — | |
| `expiry_date` | `DATE` | NO | — | `CHECK (expiry_date > mfg_date)` (Rule #4) |
| `unit_cost` | `NUMERIC(12,2)` | NO | — | `CHECK (unit_cost > 0)` |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | `UQ (batch_id, product_id)` for composite FK safety |

#### `core.stock_levels`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `warehouse_id` | `BIGINT` | NO | — | `PK`, `FK -> core.warehouses(warehouse_id)` |
| `product_id` | `BIGINT` | NO | — | `PK` |
| `batch_id` | `BIGINT` | NO | — | `PK`, composite `FK (batch_id, product_id) -> core.batches(batch_id, product_id)` |
| `qty_on_hand` | `INTEGER` | NO | `0` | `CHECK (qty_on_hand >= 0)` (Rule #5) |
| `qty_reserved` | `INTEGER` | NO | `0` | `CHECK (qty_reserved >= 0 AND qty_reserved <= qty_on_hand)` |
| `updated_at` | `TIMESTAMPTZ` | NO | `now()` | Maintained strictly by ledger triggers/procedures |

#### `core.stock_movements` *(Partitioned `RANGE (created_at)`)*
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `movement_id` | `BIGINT` | NO | Identity | `PK (movement_id, created_at)` |
| `warehouse_id` | `BIGINT` | NO | — | `FK -> core.warehouses(warehouse_id)` |
| `product_id` | `BIGINT` | NO | — | |
| `batch_id` | `BIGINT` | NO | — | Composite `FK (batch_id, product_id) -> core.batches(batch_id, product_id)` |
| `movement_type` | `VARCHAR(20)` | NO | — | `CHECK (movement_type IN ('PURCHASE_RECEIPT','SALE','RETURN','TRANSFER_IN','TRANSFER_OUT','WASTAGE','ADJUSTMENT'))` |
| `qty_delta` | `INTEGER` | NO | — | `CHECK (qty_delta <> 0)` |
| `reference_type` | `VARCHAR(30)` | NO | — | e.g., `'ORDER'`, `'GRN'`, `'TRANSFER'`, `'WASTAGE'`, `'MANUAL'` |
| `reference_id` | `BIGINT` | YES | `NULL` | Source document ID |
| `performed_by` | `BIGINT` | YES | `NULL` | `FK -> core.employees(employee_id)` |
| `notes` | `TEXT` | YES | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | Partition key (`PK` component) |

#### `core.stock_transfers` & `core.stock_transfer_items`
- `stock_transfers`: `transfer_id PK`, `transfer_number UQ`, `from_warehouse_id FK`, `to_warehouse_id FK`, `initiated_by FK`, `status` (`'INITIATED'`, `'IN_TRANSIT'`, `'RECEIVED'`, `'CANCELLED'`), `shipped_at`, `received_at`, `CHECK (from_warehouse_id <> to_warehouse_id)`.
- `stock_transfer_items`: `transfer_item_id PK`, `transfer_id FK`, `product_id`, `batch_id`, `qty` (`CHECK (qty > 0)`), composite `FK (batch_id, product_id)`.

#### `core.wastage_records`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `wastage_id` | `BIGINT` | NO | Identity | `PK` |
| `warehouse_id` | `BIGINT` | NO | — | `FK -> core.warehouses(warehouse_id)` |
| `product_id` | `BIGINT` | NO | — | |
| `batch_id` | `BIGINT` | NO | — | Composite `FK (batch_id, product_id)` |
| `qty_wasted` | `INTEGER` | NO | — | `CHECK (qty_wasted > 0)` |
| `reason` | `VARCHAR(30)` | NO | — | `CHECK (reason IN ('EXPIRED','NEAR_EXPIRY','DAMAGED','THEFT'))` |
| `unit_cost_loss` | `NUMERIC(12,2)` | NO | — | `CHECK (unit_cost_loss >= 0)` |
| `recorded_by` | `BIGINT` | NO | — | `FK -> core.employees(employee_id)` |
| `recorded_at` | `TIMESTAMPTZ` | NO | `now()` | |

#### `core.reorder_alerts`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `alert_id` | `BIGINT` | NO | Identity | `PK` |
| `warehouse_id` | `BIGINT` | NO | — | `FK -> core.warehouses(warehouse_id)` |
| `product_id` | `BIGINT` | NO | — | `FK -> core.products(product_id)` |
| `available_qty` | `INTEGER` | NO | — | `CHECK (available_qty >= 0)` |
| `reorder_level` | `INTEGER` | NO | — | `CHECK (reorder_level >= 0)` |
| `status` | `VARCHAR(20)` | NO | `'OPEN'` | `CHECK (status IN ('OPEN','ACKNOWLEDGED','RESOLVED'))` |
| `created_at` | `TIMESTAMPTZ` | NO | `now()` | |
| `resolved_at` | `TIMESTAMPTZ` | YES | `NULL` | `uidx`: at most 1 `'OPEN'` alert per `(warehouse_id, product_id)` |

---

### 3.5 Sales, Payments & Returns

#### `core.customers` & `core.addresses`
- `customers`: `customer_id PK`, `full_name VARCHAR(120) NOT NULL`, `phone VARCHAR(20) UQ NOT NULL`, `email VARCHAR(150) UQ`, `created_at TIMESTAMPTZ NOT NULL`.
- `addresses`: `address_id PK`, `customer_id FK`, `nearest_warehouse_id FK`, `label VARCHAR(30)`, `street_line VARCHAR(255) NOT NULL`, `locality VARCHAR(100) NOT NULL`, `pincode VARCHAR(10) NOT NULL`, `latitude NUMERIC(9,6)`, `longitude NUMERIC(9,6)`, `is_default BOOLEAN NOT NULL DEFAULT FALSE`.

#### `core.orders`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `order_id` | `BIGINT` | NO | Identity | `PK` |
| `order_number` | `VARCHAR(40)` | NO | — | `UQ` |
| `customer_id` | `BIGINT` | NO | — | `FK -> core.customers(customer_id)` |
| `address_id` | `BIGINT` | NO | — | `FK -> core.addresses(address_id)` |
| `warehouse_id` | `BIGINT` | NO | — | `FK -> core.warehouses(warehouse_id)` |
| `picker_id` | `BIGINT` | YES | `NULL` | `FK -> core.employees(employee_id)` |
| `rider_id` | `BIGINT` | YES | `NULL` | `FK -> core.delivery_riders(rider_id)` |
| `status` | `VARCHAR(25)` | NO | `'PLACED'` | `CHECK (status IN ('PLACED','PACKED','OUT_FOR_DELIVERY','DELIVERED','CANCELLED'))` |
| `cancellation_reason` | `VARCHAR(40)` | YES | `NULL` | e.g., `'OUT_OF_STOCK'`, `'CUSTOMER_CANCELLED'` |
| `total_amount` | `NUMERIC(12,2)` | NO | `0.00` | `CHECK (total_amount >= 0)` |
| `placed_at` | `TIMESTAMPTZ` | NO | `now()` | |
| `delivered_at` | `TIMESTAMPTZ` | YES | `NULL` | |

#### `core.order_items`
| Column | Type | Nullable | Default | Constraints / Notes |
| --- | --- | --- | --- | --- |
| `order_item_id` | `BIGINT` | NO | Identity | `PK` |
| `order_id` | `BIGINT` | NO | — | `FK -> core.orders(order_id)` |
| `product_id` | `BIGINT` | NO | — | `FK -> core.products(product_id)` |
| `batch_id` | `BIGINT` | NO | — | Composite `FK (batch_id, product_id) -> core.batches(batch_id, product_id)` |
| `qty` | `INTEGER` | NO | — | `CHECK (qty > 0)` |
| `unit_price` | `NUMERIC(12,2)` | NO | — | `CHECK (unit_price > 0 AND unit_price <= unit_mrp)` (Rule #2) |
| `unit_mrp` | `NUMERIC(12,2)` | NO | — | `CHECK (unit_mrp > 0)` |

#### `core.payments`, `core.returns`, `core.return_items`
- `payments`: `payment_id PK`, `order_id FK`, `payment_method` (`'UPI'`, `'CARD'`, `'COD'`, `'WALLET'`), `payment_status` (`'PENDING'`, `'CAPTURED'`, `'FAILED'`, `'REFUNDED'`), `amount NUMERIC(12,2) CHECK (amount > 0)`, `gateway_txn_id VARCHAR(80) UQ`, `paid_at TIMESTAMPTZ`.
- `returns`: `return_id PK`, `return_number VARCHAR(40) UQ`, `order_id FK`, `status` (`'REQUESTED'`, `'APPROVED'`, `'REJECTED'`, `'REFUNDED'`), `requested_at TIMESTAMPTZ`, `processed_at TIMESTAMPTZ`.
- `return_items`: `return_item_id PK`, `return_id FK`, `order_item_id FK`, `qty_returned INTEGER CHECK (qty_returned > 0)`, `reason VARCHAR(100)`, `refund_amount NUMERIC(12,2) CHECK (refund_amount >= 0)`.

---

## 4. Data Dictionary v1 (`audit` & `staging` Schemas)

- `audit.etl_run_log`: `run_id PK`, `pipeline_name`, `source_file`, `status` (`'RUNNING'`, `'SUCCEEDED'`, `'FAILED'`), `rows_read`, `rows_loaded`, `rows_rejected`, `started_at`, `finished_at`.
- `audit.rejected_rows`: `reject_id PK`, `run_id FK`, `source_table`, `row_number`, `raw_payload JSONB`, `error_reason TEXT`, `rejected_at TIMESTAMPTZ`.
- `audit.audit_log`: `audit_id PK`, `schema_name`, `table_name`, `operation` (`'INSERT'`, `'UPDATE'`, `'DELETE'`), `record_pk JSONB`, `old_row JSONB`, `new_row JSONB`, `changed_by`, `changed_at`.
- `staging.stg_products`, `staging.stg_suppliers`, `staging.stg_orders`, `staging.stg_stock_movements`: all-`TEXT` landing columns + `ingest_batch_id`, `loaded_at` so malformed CSVs never abort ingestion before validation.

---

## 5. Planned Index Strategy

| Index Name | Table & Definition | Query / Workload Supported |
| --- | --- | --- |
| `idx_stock_movements_wh_prod_dt` | `stock_movements (warehouse_id, product_id, created_at DESC)` | Running stock balance & store movement history (Q4) |
| `idx_stock_movements_ref` | `stock_movements (reference_type, reference_id)` | Tracing movements back to order / GRN / transfer |
| `idx_stock_levels_prod_wh` | `stock_levels (product_id, warehouse_id) INCLUDE (qty_on_hand, qty_reserved)` | Covering lookup for store stock & reorder checks (Q1, Q2) |
| `idx_batches_prod_exp` | `batches (product_id, expiry_date)` | FEFO batch allocation & 7-day expiry scan (Q3) |
| `idx_orders_wh_placed` | `orders (warehouse_id, placed_at DESC) INCLUDE (status, total_amount)` | Store revenue, AOV, and sales trend queries (Q6, Q7, Q10) |
| `idx_orders_cust_placed` | `orders (customer_id, placed_at)` | First-order-only retention query (Q9) |
| `idx_orders_active_partial` | `orders (warehouse_id, status) WHERE status IN ('PLACED','PACKED','OUT_FOR_DELIVERY')` | Live fulfillment dashboard without indexing historical rows |
| `idx_order_items_order_prod` | `order_items (order_id, product_id) INCLUDE (qty, unit_price)` | Order totals & market-basket self-joins (Q6, Q8) |
| `uidx_product_prices_current` | `UNIQUE (product_id) WHERE is_current = TRUE` | Fast current-price lookup + invariant guard |
| `uidx_reorder_alerts_open` | `UNIQUE (warehouse_id, product_id) WHERE status = 'OPEN'` | Prevents duplicate open reorder alerts |
| `idx_audit_log_changed_at` | `audit.audit_log (table_name, changed_at DESC)` | Who changed a stock record & when (Q19) |
