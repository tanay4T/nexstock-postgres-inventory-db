# Day 2: Conceptual & Logical ER Diagrams

## 1. Schema Architecture Overview

NexStock separates tables into four PostgreSQL schemas based on lifecycle and access patterns:

| Schema | Purpose | Examples |
| --- | --- | --- |
| `core` | Normalized OLTP operational tables | `products`, `batches`, `stock_movements`, `orders` |
| `staging` | Unconstrained ETL landing tables for raw messy CSVs | `stg_products`, `stg_suppliers`, `stg_stock_movements` |
| `audit` | System observability, row-level audit trail, and ETL rejects | `audit_log`, `etl_run_log`, `rejected_rows` |
| `analytics` | Star schema & materialized views for BI/reporting (Phase 5) | `dim_product`, `dim_store`, `dim_date`, `fact_sales` |

---

## 2. Conceptual ER Diagram

The conceptual model shows the high-level business entities and how stock flows from suppliers through the central warehouse and dark stores to customers.

```mermaid
erDiagram
    CATEGORY ||--o{ CATEGORY : "parent of"
    CATEGORY ||--o{ PRODUCT : classifies
    BRAND ||--o{ PRODUCT : manufactures
    PRODUCT ||--o{ PRODUCT_PRICE : "has price history"
    PRODUCT ||--o{ BATCH : "tracked as"

    SUPPLIER ||--o{ SUPPLIER_PRODUCT : supplies
    PRODUCT ||--o{ SUPPLIER_PRODUCT : "sourced from"
    SUPPLIER ||--o{ PURCHASE_ORDER : receives
    WAREHOUSE ||--o{ PURCHASE_ORDER : "orders into"
    PURCHASE_ORDER ||--o{ GRN : "fulfilled by"

    WAREHOUSE ||--o{ STOCK_LEVEL : holds
    PRODUCT ||--o{ STOCK_LEVEL : "stocked as"
    BATCH ||--o{ STOCK_LEVEL : "stored in"
    WAREHOUSE ||--o{ STOCK_MOVEMENT : "records ledger"
    BATCH ||--o{ STOCK_MOVEMENT : "moves in"
    WAREHOUSE ||--o{ STOCK_TRANSFER : "transfers between"
    WAREHOUSE ||--o{ WASTAGE_RECORD : "writes off"
    WAREHOUSE ||--o{ REORDER_ALERT : "triggers"

    WAREHOUSE ||--o{ EMPLOYEE : employs
    WAREHOUSE ||--o{ DELIVERY_RIDER : assigns
    WAREHOUSE ||--o{ ORDER : fulfills

    CUSTOMER ||--o{ ADDRESS : owns
    CUSTOMER ||--o{ ORDER : places
    ORDER ||--o{ ORDER_ITEM : contains
    ORDER ||--o{ PAYMENT : "paid via"
    ORDER ||--o{ RETURN : "may generate"
```

---

## 3. Logical ER Diagrams (Normalized BCNF Design)

To keep diagrams readable and verify every primary key (`PK`), foreign key (`FK`), and unique key (`UK`), the logical model is shown by functional domain.

### 3.1 Catalogue, Locations & Staff

```mermaid
erDiagram
    categories {
        bigint category_id PK
        bigint parent_category_id FK
        varchar category_name
        boolean is_leaf
        boolean is_returnable
        smallint return_window_days
    }

    brands {
        bigint brand_id PK
        varchar brand_name UK
    }

    products {
        bigint product_id PK
        varchar sku UK
        varchar product_name
        bigint category_id FK
        bigint brand_id FK
        varchar unit_of_measure
        numeric mrp
        integer reorder_level
        boolean is_active
    }

    product_prices {
        bigint price_id PK
        bigint product_id FK
        numeric selling_price
        timestamptz valid_from
        timestamptz valid_to
        boolean is_current
    }

    warehouses {
        bigint warehouse_id PK
        varchar warehouse_code UK
        varchar warehouse_name
        varchar warehouse_type
        varchar city
        varchar locality
        numeric service_radius_km
        boolean is_active
    }

    employees {
        bigint employee_id PK
        bigint warehouse_id FK
        varchar full_name
        varchar role
        varchar db_username UK
        boolean is_active
    }

    delivery_riders {
        bigint rider_id PK
        bigint warehouse_id FK
        varchar full_name
        varchar phone UK
        varchar vehicle_type
        boolean is_available
    }

    categories ||--o{ categories : "parent_category_id"
    categories ||--o{ products : "category_id"
    brands ||--o{ products : "brand_id"
    products ||--o{ product_prices : "product_id"
    warehouses ||--o{ employees : "warehouse_id"
    warehouses ||--o{ delivery_riders : "warehouse_id"
```

### 3.2 Supply Chain & Receiving

During Day 2 normalization, receiving was split into `grns` (delivery header) and `grn_items` (batch-level line items) so one truck delivery covering multiple PO items does not repeat header attributes.

```mermaid
erDiagram
    suppliers {
        bigint supplier_id PK
        varchar supplier_code UK
        varchar supplier_name
        varchar gstin UK
        smallint lead_time_days
        boolean is_active
    }

    supplier_products {
        bigint supplier_product_id PK
        bigint supplier_id FK
        bigint product_id FK
        numeric contract_cost
        integer min_order_qty
        date valid_from
        date valid_to
        boolean is_current
    }

    purchase_orders {
        bigint po_id PK
        varchar po_number UK
        bigint supplier_id FK
        bigint warehouse_id FK
        bigint created_by FK
        varchar status
        date expected_delivery_date
        timestamptz ordered_at
    }

    purchase_order_items {
        bigint po_item_id PK
        bigint po_id FK
        bigint product_id FK
        integer ordered_qty
        integer received_qty
        numeric unit_cost
    }

    grns {
        bigint grn_id PK
        varchar grn_number UK
        bigint po_id FK
        bigint warehouse_id FK
        bigint received_by FK
        varchar supplier_invoice_no
        timestamptz received_at
    }

    grn_items {
        bigint grn_item_id PK
        bigint grn_id FK
        bigint po_item_id FK
        bigint batch_id FK
        integer received_qty
        integer rejected_qty
        numeric unit_cost
    }

    suppliers ||--o{ supplier_products : "supplier_id"
    suppliers ||--o{ purchase_orders : "supplier_id"
    purchase_orders ||--|{ purchase_order_items : "po_id"
    purchase_orders ||--o{ grns : "po_id"
    grns ||--|{ grn_items : "grn_id"
    purchase_order_items ||--o{ grn_items : "po_item_id"
```

### 3.3 Inventory, Batches & Stock Ledger

`stock_movements` is the immutable append-only source of truth (partitioned monthly by `created_at`). `stock_levels` is a synchronized current-state projection keyed by `(warehouse_id, product_id, batch_id)`. `stock_transfers` is split into header and `stock_transfer_items` for multi-SKU store replenishment.

```mermaid
erDiagram
    batches {
        bigint batch_id PK
        bigint product_id FK
        varchar batch_code
        date mfg_date
        date expiry_date
        numeric unit_cost
    }

    stock_levels {
        bigint warehouse_id PK
        bigint product_id PK
        bigint batch_id PK
        integer qty_on_hand
        integer qty_reserved
        timestamptz updated_at
    }

    stock_movements {
        bigint movement_id PK
        timestamptz created_at PK
        bigint warehouse_id FK
        bigint product_id FK
        bigint batch_id FK
        varchar movement_type
        integer qty_delta
        varchar reference_type
        bigint reference_id
        bigint performed_by FK
    }

    stock_transfers {
        bigint transfer_id PK
        varchar transfer_number UK
        bigint from_warehouse_id FK
        bigint to_warehouse_id FK
        bigint initiated_by FK
        varchar status
        timestamptz shipped_at
        timestamptz received_at
    }

    stock_transfer_items {
        bigint transfer_item_id PK
        bigint transfer_id FK
        bigint product_id FK
        bigint batch_id FK
        integer qty
    }

    wastage_records {
        bigint wastage_id PK
        bigint warehouse_id FK
        bigint product_id FK
        bigint batch_id FK
        integer qty_wasted
        varchar reason
        numeric unit_cost_loss
        bigint recorded_by FK
        timestamptz recorded_at
    }

    reorder_alerts {
        bigint alert_id PK
        bigint warehouse_id FK
        bigint product_id FK
        integer available_qty
        integer reorder_level
        varchar status
        timestamptz created_at
        timestamptz resolved_at
    }

    batches ||--o{ stock_levels : "batch_id"
    batches ||--o{ stock_movements : "batch_id"
    batches ||--o{ wastage_records : "batch_id"
    stock_transfers ||--|{ stock_transfer_items : "transfer_id"
    batches ||--o{ stock_transfer_items : "batch_id"
```

### 3.4 Sales, Fulfillment & Returns

`order_items` snapshots `unit_price` and `unit_mrp` at purchase time, and tracks `batch_id` allocated by FEFO. `returns` and `return_items` allow partial returns within the category's return window.

```mermaid
erDiagram
    customers {
        bigint customer_id PK
        varchar full_name
        varchar phone UK
        varchar email UK
        timestamptz created_at
    }

    addresses {
        bigint address_id PK
        bigint customer_id FK
        bigint nearest_warehouse_id FK
        varchar label
        varchar street_line
        varchar locality
        varchar pincode
        numeric latitude
        numeric longitude
        boolean is_default
    }

    orders {
        bigint order_id PK
        varchar order_number UK
        bigint customer_id FK
        bigint address_id FK
        bigint warehouse_id FK
        bigint picker_id FK
        bigint rider_id FK
        varchar status
        varchar cancellation_reason
        numeric total_amount
        timestamptz placed_at
        timestamptz delivered_at
    }

    order_items {
        bigint order_item_id PK
        bigint order_id FK
        bigint product_id FK
        bigint batch_id FK
        integer qty
        numeric unit_price
        numeric unit_mrp
    }

    payments {
        bigint payment_id PK
        bigint order_id FK
        varchar payment_method
        varchar payment_status
        numeric amount
        varchar gateway_txn_id UK
        timestamptz paid_at
    }

    returns {
        bigint return_id PK
        varchar return_number UK
        bigint order_id FK
        varchar status
        timestamptz requested_at
        timestamptz processed_at
    }

    return_items {
        bigint return_item_id PK
        bigint return_id FK
        bigint order_item_id FK
        integer qty_returned
        varchar reason
        numeric refund_amount
    }

    customers ||--o{ addresses : "customer_id"
    customers ||--o{ orders : "customer_id"
    addresses ||--o{ orders : "address_id"
    orders ||--|{ order_items : "order_id"
    orders ||--o{ payments : "order_id"
    orders ||--o{ returns : "order_id"
    returns ||--|{ return_items : "return_id"
    order_items ||--o{ return_items : "order_item_id"
```

### 3.5 System & Audit (`audit` schema)

```mermaid
erDiagram
    etl_run_log {
        bigint run_id PK
        varchar pipeline_name
        varchar source_file
        varchar status
        integer rows_read
        integer rows_loaded
        integer rows_rejected
        timestamptz started_at
        timestamptz finished_at
    }

    rejected_rows {
        bigint reject_id PK
        bigint run_id FK
        varchar source_table
        integer row_number
        jsonb raw_payload
        text error_reason
        timestamptz rejected_at
    }

    audit_log {
        bigint audit_id PK
        varchar schema_name
        varchar table_name
        varchar operation
        jsonb record_pk
        jsonb old_row
        jsonb new_row
        varchar changed_by
        timestamptz changed_at
    }

    etl_run_log ||--o{ rejected_rows : "run_id"
```
