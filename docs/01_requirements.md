# Day 1: NexStock Requirements & Domain Specification

## 1. Business Overview

NexStock is a simplified learning model of a quick-commerce **dark store** inventory and operations database (similar to Zepto, Blinkit, or Instamart).

A dark store is a small local warehouse, closed to walk-in customers, serving a 2–3 km delivery radius. It holds roughly 3,000–5,000 SKUs to fulfill orders in ~10 minutes.

### End-to-End Operational Flow

```text
Supplier ──(PO)──▶ Central Warehouse ──(Stock Transfer)──▶ Dark Store Shelf
                         │                                        │
                    (GRN, receiving)                       (Customer order)
                                                                  ▼
                     Customer ◀──(Delivery)── Rider ◀──(Picklist)── Picker
```

### Domain Vocabulary

| Term | Meaning |
| --- | --- |
| **SKU** | One sellable product variant (e.g., Amul Milk 500ml is a different SKU from 1L) |
| **PO (Purchase Order)** | Order the company places with a supplier |
| **GRN (Goods Received Note)** | Record created when goods physically arrive at a warehouse |
| **Batch / Lot** | Group of units with the same manufacturing and expiry date |
| **FEFO** | First-Expired-First-Out: sell the earliest-expiring eligible batch first |
| **Reorder level** | Minimum stock threshold that triggers a replenishment / new purchase order |
| **Shrinkage / Wastage** | Stock lost to expiry, damage, or theft |
| **Picklist** | List of items and batches a picker collects for an order |
| **MRP** | Maximum Retail Price printed on the product pack |

---

## 2. Planned Entity Groups

| Group | Tables |
| --- | --- |
| **Catalogue** | `categories` (self-referencing tree), `brands`, `products`, `product_prices` (SCD Type 2 price history) |
| **Supply** | `suppliers`, `supplier_products`, `purchase_orders`, `purchase_order_items`, `grns` |
| **Locations** | `warehouses` (central + dark stores), `stock_levels` (current quantity per store, product, and batch) |
| **Inventory** | `batches`, `stock_movements` (~1M-row ledger), `stock_transfers`, `wastage_records` |
| **Sales** | `customers`, `addresses`, `orders`, `order_items`, `payments`, `returns` |
| **Operations** | `employees` (pickers, managers), `delivery_riders` |
| **System** | `audit_log`, `etl_run_log`, `rejected_rows` |

---

## 3. Business Rules

These rules drive schema constraints, triggers, stored functions, row-level security, and pgTAP tests:

1. Every product belongs to exactly one leaf category, and categories can nest to any depth.
2. Every product has a unique SKU code and an MRP. The selling price can never exceed the MRP.
3. Stock is tracked per warehouse, per product, and per batch.
4. Every batch has a manufacturing date and an expiry date, and expiry must be after manufacture.
5. Stock quantity can never go negative.
6. Every change in stock must create a `stock_movements` row. Quantities are never edited silently.
7. Movement types are fixed: `PURCHASE_RECEIPT`, `SALE`, `RETURN`, `TRANSFER_IN`, `TRANSFER_OUT`, `WASTAGE`, `ADJUSTMENT`.
8. Sales must pick from the earliest-expiring batch first (**FEFO**).
9. Products within 2 days of expiry cannot be sold and must be flagged for wastage.
10. A purchase order moves through fixed states: `DRAFT` → `APPROVED` → `PARTIALLY_RECEIVED` → `RECEIVED` (or `CANCELLED`). It cannot skip states.
11. Received quantity cannot exceed ordered quantity by more than 5%.
12. An order moves through `PLACED` → `PACKED` → `OUT_FOR_DELIVERY` → `DELIVERED` (or `CANCELLED`).
13. An order can only be placed if every item has enough eligible stock in the customer's dark store.
14. A return is allowed only within a set window after delivery, and only for returnable categories.
15. When stock falls below the reorder level, a reorder alert is created.
16. A dark store manager can only see their own store's data (Row-Level Security).
17. Price changes never overwrite old prices; full price history is kept (SCD Type 2).

---

## 4. Business Questions the Database Must Answer

Every query in `sql/queries/` maps to one of these 20 core questions:

### Inventory
1. What is the current stock of each product in each store?
2. Which products are below reorder level right now?
3. Which batches expire in the next 7 days?
4. What is the running stock balance of a product over time?
5. Which products are dead stock (no sales in 30 days)?

### Sales
6. What are the top 10 products by revenue per store per month?
7. What is the daily and monthly sales trend, including growth versus the previous month?
8. Which products are bought together most often?
9. Which customers placed their first order but never a second?
10. What is the average order value per store?
11. Which categories contribute 80% of revenue (ABC analysis)?

### Supply Chain
12. Which suppliers deliver late, and by how many days on average?
13. What is the fill rate (`received / ordered`) per supplier?
14. What is the cost trend of a product across suppliers?

### Operations & Loss
15. How much stock value was lost to wastage per category?
16. What is the return rate by product?
17. How many orders were cancelled because an item was out of stock?

### Data & System
18. What was the price of a product on a given past date?
19. Who changed a stock record, and when? (audit)
20. Which rows were rejected during the last ETL run, and why?

---

## 5. Target Data Volumes

| Table | Target Rows |
| --- | --- |
| `products` | 3,000 |
| `warehouses` | 1 central + 20 dark stores |
| `customers` | 50,000 |
| `orders` | 150,000 |
| `order_items` | ~450,000 |
| `stock_movements` | ~1,000,000 |
| `purchase_orders` & `purchase_order_items` | ~20,000 |

---

## 6. Day 1 Interview Prep Notes

1. **Why do we store stock changes as movements instead of just updating a quantity?**
   - An immutable `stock_movements` ledger gives a complete audit trail (who changed stock, when, why, and by how much), enables time-travel / running balance calculations, supports reconciliation when discrepancies occur, and avoids silent overwrites. `stock_levels` acts as a fast current-state projection derived from/synchronized with movements.

2. **What is the difference between a business rule and a constraint?**
   - A **business rule** is a policy defined by the domain (e.g., *"Selling price can never exceed MRP"*, *"FEFO allocation"*, *"PO cannot skip states"*). A **constraint** (or trigger/RLS policy/function) is a database mechanism used to enforce that rule structurally (`CHECK`, `UNIQUE`, `FOREIGN KEY`, `EXCLUDE`, triggers). Some business rules map to declarative constraints; multi-row or state-machine rules often require triggers or transactional functions.

3. **Why track stock per batch instead of per product?**
   - Perishable groceries and FMCG items have different manufacturing and expiry dates per delivery lot. Tracking at the `(warehouse_id, product_id, batch_id)` level is required to enforce FEFO picking, quarantine near-expiry stock (within 2 days of expiry), record accurate wastage, and support supplier/batch recalls.
