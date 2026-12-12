# NexStock Benchmark & Search Evidence Report

> Phase 3 baseline measurements captured on PostgreSQL 16 (Docker, 150,000 orders / 441,629 order items / 1,000,000 stock movements).

---

## 1. Day 11: Base Tables vs Materialized View (`analytics.mv_daily_sales`)

Query: Monthly order count and revenue per dark store across all delivered orders in 2026 (`240` output rows).

| Approach | Planning Time | Execution Time | Buffers & Memory | Speedup |
| --- | --- | --- | --- | --- |
| Base tables (`core.orders` JOIN `core.order_items`) | `1.180 ms` | **`460.667 ms`** | `shared hit=3443 read=2626`, `temp read=3546 written=3554`, External Merge Disk `15824kB` | `1.0x` |
| Materialized view (`analytics.mv_daily_sales`) | `0.827 ms` | **`4.265 ms`** | `shared hit=6 read=59`, Quicksort Memory `36kB` | **`108.0x`** |

### Base-Table Plan (`460.667 ms`)

```text
GroupAggregate  (cost=73510.64..83342.84 rows=141910 width=48) (actual time=355.246..458.790 rows=240 loops=1)
  Group Key: o.warehouse_id, ((date_trunc('month'::text, o.placed_at))::date)
  Buffers: shared hit=3443 read=2626, temp read=3546 written=3554
  ->  Sort  (cost=73510.64..74560.47 rows=419930 width=26) (actual time=354.922..387.508 rows=441607 loops=1)
        Sort Method: external merge  Disk: 15824kB
        ->  Hash Join  (actual time=33.741..210.919 rows=441607 loops=1)
              ->  Seq Scan on order_items oi  (actual time=0.008..39.230 rows=441629 loops=1)
              ->  Hash  (actual time=33.333..33.334 rows=142572 loops=1)
                    ->  Seq Scan on orders o  (actual time=0.010..16.804 rows=142572 loops=1)
Execution Time: 460.667 ms
```

### Materialized View Plan (`4.265 ms`)

```text
Sort  (cost=310.89..312.72 rows=730 width=72) (actual time=4.047..4.054 rows=240 loops=1)
  Sort Method: quicksort  Memory: 36kB
  Buffers: shared hit=6 read=59
  ->  HashAggregate  (actual time=3.924..3.967 rows=240 loops=1)
        ->  Seq Scan on mv_daily_sales  (actual time=0.225..2.776 rows=7300 loops=1)
Execution Time: 4.265 ms
```

*(Phase 4 will expand this report with index before/after benchmarks and partition-pruning `EXPLAIN ANALYZE` proofs.)*

---

## 2. Day 12: Hybrid Product Search (`core.search_products`)

Combines weighted full-text search (`tsvector` + `websearch_to_tsquery`) with `pg_trgm` trigram similarity (`GIN` indexes on `search_vector` and `name`).

| Query | Mode Tested | Top Matches Returned |
| --- | --- | --- |
| `'amul milk'` | Exact full-text match | `Amul Gold Milk 1L` (`1.498`), `Amul Strong Milk 500ml` (`1.498`), `Amul Taaza Fresh Milk 500ml` (`1.497`) |
| `'amull mik'` | Typo tolerance (`pg_trgm`) | `Amul Mini Pasta & Vermicelli 500g` (`0.545`), `Amul Mini Buns & Pav 200g` (`0.545`), `Amul Mild Glucose & Marie 150g` (`0.545`) |
| `'dairy -salted'` | `websearch_to_tsquery` exclusion | `Mother Dairy Select Cornflakes & Muesli 250g` (`0.538`), `Mother Dairy Strong Shampoo & Conditioner 650ml` (`0.538`), `Mother Dairy Strong Blended Masalas 100g` (`0.538`) |
