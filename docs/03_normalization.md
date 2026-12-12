# Day 2: Functional Dependencies & Normalization Walkthrough

This document demonstrates how raw operational spreadsheets and flat feeds from quick-commerce operations are normalized step by step from **UNF → 1NF → 2NF → 3NF → BCNF**, along with notes on **4NF** and **5NF**.

---

## Example 1: Messy Customer Order & Delivery Sheet

Suppose the operations team initially tracks customer orders in a single flat spreadsheet (`raw_orders_sheet`).

### UNF (Unnormalized Form)

| order_no | placed_at | cust_name | cust_phone | delivery_addr | dark_store | store_city | items_ordered | payment_info |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| ORD-1001 | 2026-10-01 09:12 | Rohan Mehta | 9820011122 | 402 Sea Breeze, Bandra W, 400050 | DS-MUM-01 (Bandra) | Mumbai | `Amul Milk 500ml x2 @27 (B-091, exp 2026-10-06); Bread x1 @45 (B-102, exp 2026-10-05)` | `UPI / TXN991 / 99.00` |
| ORD-1002 | 2026-10-01 09:15 | Rohan Mehta | 9820011122 | 402 Sea Breeze, Bandra W, 400050 | DS-MUM-01 (Bandra) | Mumbai | `Eggs 6pc x1 @60 (B-205, exp 2026-10-14)` | `COD / NA / 60.00` |

**Problems in UNF:**
- Repeating group in `items_ordered` (multiple products, quantities, prices, and batch expiries packed into one cell).
- Composite attributes in `dark_store`, `delivery_addr`, and `payment_info`.
- Massive customer and store duplication (`Rohan Mehta`, `400050`, `Mumbai` repeated on every order).

### 1NF (First Normal Form)

Rules: Atomic values only, no repeating groups, define a primary key.

We flatten repeating items so each row represents one `(order_no, sku, batch_code)` line, and split composite attributes (`payment_method`, `gateway_txn_id`, `pincode`, `dark_store_code`, `dark_store_name`).

**Candidate Key:** `(order_no, sku, batch_code)`

**Functional Dependencies (FDs):**
- `order_no → placed_at, cust_phone, cust_name, delivery_addr, pincode, dark_store_code, dark_store_name, store_city, payment_method, gateway_txn_id, payment_amount`
- `cust_phone → cust_name`
- `dark_store_code → dark_store_name, store_city`
- `sku → product_name, mrp`
- `(sku, batch_code) → expiry_date`
- `(order_no, sku, batch_code) → qty, unit_price`

### 2NF (Second Normal Form)

Rule: Already in 1NF, and **no partial dependencies** (every non-key attribute must depend on the *entire* composite primary key, not just part of it).

Violations in 1NF:
- `placed_at`, `cust_phone`, `dark_store_code`, `payment_method`, etc. depend only on `order_no` (part of the key).
- `product_name`, `mrp` depend only on `sku`.
- `expiry_date` depends only on `(sku, batch_code)`.

**Decomposition into 2NF relations:**
1. `order_headers(order_no PK, placed_at, cust_phone, cust_name, delivery_addr, pincode, dark_store_code, dark_store_name, store_city, payment_method, gateway_txn_id, payment_amount)`
2. `products(sku PK, product_name, mrp)`
3. `batches(sku PK, batch_code PK, expiry_date)`
4. `order_lines(order_no PK/FK, sku PK/FK, batch_code PK/FK, qty, unit_price)`

### 3NF (Third Normal Form)

Rule: Already in 2NF, and **no transitive dependencies** (non-key attributes must depend only on the key, not on another non-key attribute).

Violations in `order_headers`:
- `order_no → cust_phone → cust_name` (customer name depends transitively on `cust_phone`).
- `order_no → dark_store_code → dark_store_name, store_city` (store details depend transitively on `dark_store_code`).
- A customer can have multiple saved addresses (`Home`, `Office`), and an order can have separate/retried `payments` (one-to-many).

**Decomposition into 3NF relations:**
- `customers(customer_id PK, full_name, phone UK)`
- `addresses(address_id PK, customer_id FK, street_line, locality, pincode, nearest_warehouse_id FK)`
- `warehouses(warehouse_id PK, warehouse_code UK, warehouse_name, warehouse_type, city)`
- `orders(order_id PK, order_number UK, customer_id FK, address_id FK, warehouse_id FK, placed_at, status)`
- `payments(payment_id PK, order_id FK, payment_method, gateway_txn_id UK, amount, payment_status)`
- `products(product_id PK, sku UK, product_name, mrp)`
- `batches(batch_id PK, product_id FK, batch_code, expiry_date)` — with `UNIQUE (product_id, batch_code)`
- `order_items(order_item_id PK, order_id FK, product_id FK, batch_id FK, qty, unit_price, unit_mrp)`

### BCNF (Boyce-Codd Normal Form)

Rule: For every non-trivial FD `X → Y`, `X` must be a **superkey**.

Check `order_items`:
- Wait: if `batch_id` already determines `product_id` (`batch_id → product_id`), then in `(order_id, product_id, batch_id)`, `batch_id` is a determinant that is *not* a superkey!
- Why keep `product_id` on `order_items`? Either:
  1. Treat `order_items` as keyed by `order_item_id` with a composite foreign key `(batch_id, product_id) REFERENCES batches(batch_id, product_id)` so `(batch_id)` uniquely determines `product_id` via `batches` rather than creating an independent anomaly, OR
  2. Derive `product_id` from `batches` if strict BCNF without redundant FKs is desired. Keeping the composite FK `(batch_id, product_id) → batches(batch_id, product_id)` prevents an `order_item` from ever pairing `product_A` with a batch belonging to `product_B`.

---

## Example 2: Messy Purchase Order & Goods Received Note (GRN) Log

In quick-commerce procurement, one Purchase Order (`PO-501`) can arrive across multiple partial truck deliveries (GRNs), and each delivery contains multiple SKUs and batches.

### UNF → 1NF

**Messy flat table:** `raw_po_receiving(po_no, supplier_name, supplier_gstin, warehouse_code, sku, ordered_qty, unit_cost, grn_list)`
where `grn_list` is `"GRN-11 (2026-10-01): 40 units batch B1 exp 2026-12-01; GRN-12 (2026-10-03): 10 units batch B2 exp 2026-12-10"`.

Flattening `grn_list` to 1NF gives candidate key `(po_no, sku, grn_no, batch_code)`.

### Functional Dependencies & Partial/Transitive Violations

- `po_no → supplier_gstin, warehouse_code, ordered_at, po_status` (partial dependency on `po_no`)
- `supplier_gstin → supplier_name, lead_time_days` (transitive dependency via `supplier_gstin`)
- `(po_no, sku) → ordered_qty, unit_cost` (partial dependency on `(po_no, sku)`)
- `grn_no → po_no, warehouse_code, received_at, received_by, supplier_invoice_no` (partial dependency on `grn_no`)
- `(sku, batch_code) → mfg_date, expiry_date` (partial dependency on `(sku, batch_code)`)
- `(grn_no, po_no, sku, batch_code) → received_qty, rejected_qty`

### BCNF Result

Splitting strictly by determinant produces:
1. `suppliers(supplier_id PK, supplier_code UK, supplier_name, gstin UK, lead_time_days)`
2. `purchase_orders(po_id PK, po_number UK, supplier_id FK, warehouse_id FK, status, ordered_at)`
3. `purchase_order_items(po_item_id PK, po_id FK, product_id FK, ordered_qty, unit_cost)` with `UNIQUE (po_id, product_id)`
4. `grns(grn_id PK, grn_number UK, po_id FK, warehouse_id FK, received_by FK, supplier_invoice_no, received_at)`
5. `batches(batch_id PK, product_id FK, batch_code, mfg_date, expiry_date)`
6. `grn_items(grn_item_id PK, grn_id FK, po_item_id FK, batch_id FK, received_qty, rejected_qty, unit_cost)`

**Why this matters:** Now a supplier GSTIN change updates 1 row in `suppliers`, a single truck delivery (`grns`) records its header once, and partial deliveries across multiple batches never duplicate `ordered_qty` (preventing inflated `SUM(ordered_qty)` bugs in fill-rate queries!).

---

## Example 3: Catalogue, Nested Categories & SCD Type 2 Price History

### Messy Flat Product Sheet (UNF / 1NF)

`raw_catalogue(sku, product_name, brand_name, category_path, mrp, selling_price, price_effective_from, supplier_names)`

Example row:
- `sku`: `AMUL-MILK-500`
- `category_path`: `Food > Dairy > Milk`
- `mrp`: `28.00`
- `selling_price`: `27.00` (was `26.00` last month)
- `supplier_names`: `Amul Fed Dairy, Metro Cash & Carry`

### Violations & Normalization Steps

1. **1NF:** `supplier_names` is multi-valued and `category_path` is a packed hierarchy string.
   - Extract `supplier_products` (many-to-many junction between `suppliers` and `products`).
   - Model `categories` as a self-referencing adjacency tree (`category_id`, `parent_category_id`) queried with recursive CTEs.
2. **2NF / 3NF:**
   - `brand_name` depends on `brand_id`, not on `sku` directly -> `brands(brand_id, brand_name)`.
   - `selling_price` changes over time independently of `product_name` and `brand_id`. Putting `selling_price` in `products` overwrites history and fails Question 18 (*"What was the price of a product on a given past date?"*).
   - Extract `product_prices(price_id PK, product_id FK, selling_price, valid_from, valid_to, is_current)` (SCD Type 2).
3. **BCNF Check on `product_prices`:**
   - Every valid price interval for a product has no overlapping `[valid_from, valid_to)` ranges (enforced via PostgreSQL `EXCLUDE USING gist` constraint on `(product_id WITH =, tstzrange(valid_from, COALESCE(valid_to, 'infinity')) WITH &&)`).
   - Every non-key attribute (`selling_price`, `valid_to`, `is_current`) depends solely on the key `(product_id, valid_from)`.

---

## Brief Note on 4NF and 5NF

### 4NF (Fourth Normal Form — Multi-Valued Dependencies)

A relation is in 4NF if it is in BCNF and contains **no non-trivial multi-valued dependencies (MVDs)** (`X ↠ Y`).

- **Quick-commerce example:** Suppose a table `product_channels_and_tags(product_id, supplier_id, dietary_tag)` stores *both* which suppliers carry a product and which dietary tags (`vegetarian`, `gluten_free`, `organic`) apply to it. Since `supplier_id` and `dietary_tag` are independent of each other for a given `product_id`, storing them in one table forces a Cartesian product (`2 suppliers × 3 tags = 6 rows`).
- **Resolution:** Decompose into two independent tables: `supplier_products(supplier_id, product_id)` and `product_tags(product_id, tag_id)`.

### 5NF (Fifth Normal Form / Project-Join Normal Form)

A relation is in 5NF if every join dependency is implied by the candidate keys — meaning a ternary relationship can only be decomposed if no information is lost when re-joining.

- **Quick-commerce example:** Consider `(supplier_id, warehouse_id, product_id)` meaning *"Supplier S is authorized to deliver Product P to Warehouse W"*.
  - If authorization is independent across pairs (Supplier S supplies Product P, Supplier S services Warehouse W, and Warehouse W stocks Product P -> then S *must* supply P to W), it can be split into three 2-column projections.
  - However, if Amul supplies Milk to Mumbai Dark Store 1, *and* supplies Butter to Mumbai Dark Store 2, *without* supplying Butter to Dark Store 1 (due to cold-chain capacity), decomposing into three 2-way tables creates spurious tuples upon join! Therefore, keeping `supplier_warehouse_products(supplier_id, warehouse_id, product_id)` (or `supplier_products` when global) as a single ternary relation is already in 5NF.
