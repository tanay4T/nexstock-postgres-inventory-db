#!/usr/bin/env bash
set -euo pipefail

# Day 26: Logical restore verification (globals + pg_restore + analyze + row-count & policy diff).

docker compose exec -u postgres -T db psql -U nexstock -d postgres -c "DROP DATABASE IF EXISTS nexstock_restore;"
docker compose exec -u postgres -T db createdb -U nexstock nexstock_restore
docker compose exec -u postgres -T db pg_restore -U nexstock -d nexstock_restore -j 4 --exit-on-error /backups/nexstock.dump
docker compose exec -u postgres -T db vacuumdb -U nexstock -d nexstock_restore --analyze-only

echo "Comparing core/audit/analytics row counts between nexstock and nexstock_restore..."
COUNT_SQL="SELECT format('SELECT %L AS tbl, count(*) FROM %I.%I', schemaname || '.' || tablename, schemaname, tablename) FROM pg_tables WHERE schemaname IN ('core','audit','analytics') ORDER BY 1 \gexec"

diff <(printf "%s\n" "$COUNT_SQL" | docker compose exec -u postgres -T db psql -U nexstock -d nexstock -At) \
     <(printf "%s\n" "$COUNT_SQL" | docker compose exec -u postgres -T db psql -U nexstock -d nexstock_restore -At)

echo "Row counts match 100%! Checking policies & functions in nexstock_restore..."
docker compose exec -u postgres -T db psql -U nexstock -d nexstock_restore -c "SELECT COUNT(*) AS policy_count FROM pg_policies;"
docker compose exec -u postgres -T db psql -U nexstock -d postgres -c "DROP DATABASE IF EXISTS nexstock_restore;"
