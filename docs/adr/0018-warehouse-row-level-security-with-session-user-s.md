# ADR-018: Warehouse Row-Level Security with `session_user` & `SECURITY DEFINER` Workflows

- **Status:** Accepted (Phase 5)
- **Context:** Store clerks (`nx_warehouse_clerk`) must only read/mutate their assigned store's inventory and orders, while database triggers need write access to `stock_levels` and `change_log`.
- **Decision:** Enable RLS on `stock_levels`, `stock_movements`, `orders`, `wastage_records`, and `order_items` using `warehouse_id = ANY (core.visible_warehouses())`, where `visible_warehouses()` inspects `session_user` (not `current_user`). Set `security_invoker = true` on operational views, revoke direct table writes from clerks, and mark `place_order`, `receive_goods`, and `process_return` `SECURITY DEFINER SET search_path = core, pg_temp`.
- **Consequences:**
  - *Pros:* RLS filter pushes into partition indexes (`1.15 ms` vs `1.03 ms` superuser on 1M rows), and analysts see customer data only through `analytics.v_customers_masked`.
  - *Cons:* Superusers and table owners bypass RLS by design; materialized views do not support RLS and are withheld from store clerks.
