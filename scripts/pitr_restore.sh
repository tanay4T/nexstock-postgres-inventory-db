#!/usr/bin/env bash
set -euo pipefail

# Day 26: Point-in-Time Recovery (PITR) into an isolated container on port 5433.
# Never modifies the production volume or writes to production /archive.

TARGET="${1:-before_disaster}"

docker rm -f nexstock_pitr >/dev/null 2>&1 || true
docker volume rm -f nexstock_pgrestore >/dev/null 2>&1 || true
docker volume create nexstock_pgrestore >/dev/null

docker run --rm \
  -v nexstock_pgrestore:/restore \
  -v nexstock_pgbackups:/backups:ro \
  -v nexstock_pgarchive:/archive:ro \
  postgres:16 bash -c "
    cp -a /backups/base_001/. /restore/
    cat >> /restore/postgresql.auto.conf <<EOF
restore_command = 'cp /archive/%f %p'
recovery_target_name = '$TARGET'
recovery_target_action = 'promote'
EOF
    touch /restore/recovery.signal
    chown -R postgres:postgres /restore && chmod 700 /restore
  "

docker run -d --name nexstock_pitr \
  -v nexstock_pgrestore:/var/lib/postgresql/data \
  -v nexstock_pgarchive:/archive:ro \
  -p 5433:5432 \
  postgres:16

echo "Waiting for PITR recovery & promotion on port 5433..."
for _ in $(seq 1 30); do
  if [ "$(docker exec nexstock_pitr psql -U nexstock -d nexstock -At -c 'SELECT NOT pg_is_in_recovery();' 2>/dev/null || echo f)" = "t" ]; then
    break
  fi
  sleep 1
done

docker logs --tail 25 nexstock_pitr
