#!/usr/bin/env bash
set -euo pipefail

# Day 26: Logical dump (custom + directory), globals (roles), and verified physical pg_basebackup.

docker compose exec -u root -T db chown -R postgres:postgres /archive /backups

echo "Switching WAL and verifying archiver..."
docker compose exec -u postgres -T db psql -U nexstock -d nexstock -c "SELECT pg_switch_wal();"
docker compose exec -u postgres -T db psql -U nexstock -d nexstock -c "SELECT archived_count, failed_count, last_archived_wal FROM pg_stat_archiver;"

echo "Running logical pg_dump (custom + parallel directory) and pg_dumpall --globals-only..."
docker compose exec -u postgres -T db rm -rf /backups/nexstock.dump /backups/nexstock_dir /backups/globals.sql /backups/base_001
docker compose exec -u postgres -T db pg_dump -U nexstock -Fc -Z 6 -f /backups/nexstock.dump nexstock
docker compose exec -u postgres -T db pg_dump -U nexstock -Fd -j 4 -f /backups/nexstock_dir nexstock
docker compose exec -u postgres -T db pg_dumpall -U nexstock --globals-only -f /backups/globals.sql

echo "Running physical pg_basebackup + pg_verifybackup..."
docker compose exec -u postgres -T db pg_basebackup -U nexstock -D /backups/base_001 -Fp -X stream -c fast
docker compose exec -u postgres -T db pg_verifybackup /backups/base_001

docker compose exec -u postgres -T db du -sh /backups/*
