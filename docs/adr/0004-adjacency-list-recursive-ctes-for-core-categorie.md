# ADR-004: Adjacency List + Recursive CTEs for `core.categories`

- **Status:** Accepted
- **Context:** Business rule #1 requires nested categories of arbitrary depth (`Food -> Dairy -> Milk`), with products attached only to leaf categories.
- **Decision:** Use a simple self-referencing adjacency list (`parent_category_id REFERENCES core.categories(category_id)`) queried via PostgreSQL `WITH RECURSIVE` CTEs, plus an `is_leaf` flag enforced by trigger.
- **Alternatives Considered:** Nested Set (`lft`/`rgt` — expensive subtree inserts/moves) or PostgreSQL `ltree` extension (fast path queries, but non-standard SQL and hides recursive CTE practice).
- **Consequences:**
  - *Pros:* Standard SQL, effortless reparenting, and directly showcases recursive CTE skills.
  - *Cons:* Deep subtree aggregations scan via recursion; mitigated by a small category table (~100–300 rows) and an optional materialized view in Phase 5.
