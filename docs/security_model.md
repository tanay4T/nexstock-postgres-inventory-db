# Day 24: NexStock Security & Access Control Model

## 1. Access Matrix

| Capability | `nx_admin` | `nx_analyst` | `nx_warehouse_clerk` | `nx_readonly` |
| --- | --- | --- | --- | --- |
| Catalogue (`products`, `categories`, `brands`) | Full | Read | Read | Via `analytics` only |
| Stock & orders (`stock_levels`, `stock_movements`, `orders`, `order_items`, `wastage_records`) | All stores, write | All stores, read | **Own store** read (RLS); writes via `SECURITY DEFINER` functions only | None |
| Customer PII (`email`, `phone`, `full_name`) | Full | Blocked (column-level `SELECT (customer_id, city, created_at)` + `analytics.v_customers_masked`) | None | `analytics.v_customers_masked` only |
| Supplier terms & history | Full | Read | None | None |
| `audit` & `staging` | Full | None | None | None |
| `analytics` (star schema & MVs) | Full | Read | None | Read |
| Workflow functions (`place_order`, `receive_goods`, `process_return`) | Execute | None | Execute (enforces `visible_warehouses()`) | None |

---

## 2. Key Design Controls

1. **Public Hardening:** `REVOKE ALL ON DATABASE nexstock FROM PUBLIC` and `ALTER DEFAULT PRIVILEGES ... REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC` prevent unprivileged logins from invoking workflow functions.
2. **Row-Level Security (`session_user`):** `core.visible_warehouses()` evaluates `session_user` (never `current_user`) with `SECURITY DEFINER` and `SET search_path = core, pg_temp`, ensuring RLS works reliably even inside `SECURITY DEFINER` workflows.
3. **Caller-Aware Views:** Operational views (`v_current_stock`, `v_reorder_alerts`, `v_expiring_batches`, `v_order_summary`, `v_active_stores`) use `security_invoker = true` so they inherit the caller's RLS filter instead of running as the superuser view owner.
4. **Superuser Bypass Note:** Database superusers (`nexstock`) and table owners bypass RLS by design in PostgreSQL—always test RLS policies using `SET SESSION AUTHORIZATION <login_role>` or real non-superuser logins.
5. **Materialized Views:** PostgreSQL materialized views do not support RLS, so clerks (`nx_warehouse_clerk`) have zero grants on `analytics`.

See [docs/privilege_matrix.md](privilege_matrix.md) for the live exported object matrix and `pg_policies` listing.
