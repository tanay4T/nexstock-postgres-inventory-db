#!/usr/bin/env bash
set -euo pipefail

DB_USER="${POSTGRES_USER:-nexstock}"
DB_NAME="${POSTGRES_DB:-nexstock}"

for dir in "$@"; do
  for f in /sql/"$dir"/*.sql; do
    [ -e "$f" ] || continue
    echo ">> $dir/$(basename "$f")"
    psql -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -q -f "$f"
  done

  if [ "$dir" = "06_security" ]; then
    set_role_pw() {
      local role_name="$1"
      local role_pw="$2"
      if [ -n "$role_pw" ]; then
        psql -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -q \
          -v rname="$role_name" -v rpw="$role_pw" <<'SQL'
SELECT format('ALTER ROLE %I WITH PASSWORD %L', :'rname', :'rpw') \gexec
SQL
      fi
    }
    set_role_pw "admin_sam"    "${NX_ADMIN_SAM_PWD:-${ADMIN_PW:-}}"
    set_role_pw "analyst_asha" "${NX_ANALYST_ASHA_PWD:-${ANALYST_PW:-}}"
    set_role_pw "clerk_mumbai" "${NX_CLERK_MUMBAI_PWD:-${CLERK_PW:-}}"
    set_role_pw "clerk_delhi"  "${NX_CLERK_DELHI_PWD:-${CLERK_PW:-}}"
    set_role_pw "viewer_ravi"  "${NX_VIEWER_RAVI_PWD:-${VIEWER_PW:-}}"
  fi
done
