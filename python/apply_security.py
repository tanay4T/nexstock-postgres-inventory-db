"""
Day 24: Applies sql/06_security/*.sql, sets login passwords from .env,
exports docs/privilege_matrix.md, and measures RLS overhead on stock_movements.
"""

from __future__ import annotations

import os
import pathlib
from dotenv import load_dotenv
import psycopg
from psycopg import sql

load_dotenv()
DSN = os.getenv("DATABASE_URL", "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock")

ROLE_ENV_MAP = {
    "admin_sam": "NX_ADMIN_SAM_PWD",
    "analyst_asha": "NX_ANALYST_ASHA_PWD",
    "clerk_mumbai": "NX_CLERK_MUMBAI_PWD",
    "clerk_delhi": "NX_CLERK_DELHI_PWD",
    "viewer_ravi": "NX_VIEWER_RAVI_PWD",
}


def main() -> None:
    with psycopg.connect(DSN) as conn:
        for script in sorted(pathlib.Path("sql/06_security").glob("*.sql")):
            print(f"Applying {script}...")
            conn.execute(script.read_text(encoding="utf-8"))
        conn.commit()

        # Set passwords from git-ignored .env
        for role_name, env_key in ROLE_ENV_MAP.items():
            pwd = os.getenv(env_key)
            if not pwd:
                raise RuntimeError(f"Missing password env var {env_key} in .env")
            conn.execute(
                sql.SQL("ALTER ROLE {} WITH PASSWORD {}").format(
                    sql.Identifier(role_name), sql.Literal(pwd)
                )
            )
        conn.commit()

        # Export privilege matrix
        rows = conn.execute(
            """
            SELECT
              r.rolname,
              n.nspname || '.' || c.relname AS object_name,
              has_table_privilege(r.rolname, c.oid, 'SELECT') AS can_select,
              has_table_privilege(r.rolname, c.oid, 'INSERT') AS can_insert,
              has_table_privilege(r.rolname, c.oid, 'UPDATE') AS can_update,
              has_table_privilege(r.rolname, c.oid, 'DELETE') AS can_delete
            FROM pg_roles r
            CROSS JOIN pg_class c
            JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE r.rolname LIKE 'nx\\_%' ESCAPE '\\'
              AND n.nspname IN ('core', 'audit', 'analytics', 'staging')
              AND c.relkind IN ('r', 'p', 'v', 'm')
              AND NOT c.relispartition
            ORDER BY 1, 2;
            """
        ).fetchall()

        policies = conn.execute(
            "SELECT schemaname, tablename, policyname, roles, cmd, qual "
            "FROM pg_policies ORDER BY 1, 2, 3;"
        ).fetchall()

    lines = [
        "# NexStock Privilege Matrix & Active RLS Policies",
        "",
        "## Role-to-Object Privilege Matrix",
        "",
        "| Role | Object | SELECT | INSERT | UPDATE | DELETE |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for rol, obj, s, i, u, d in rows:
        if any((s, i, u, d)):
            lines.append(f"| `{rol}` | `{obj}` | {s} | {i} | {u} | {d} |")

    lines.extend([
        "",
        "## Active Row-Level Security Policies (`pg_policies`)",
        "",
        "| Table | Policy | Roles | Command | Using Expression |",
        "| --- | --- | --- | --- | --- |",
    ])
    for sch, tbl, pol, roles, cmd, qual in policies:
        lines.append(f"| `{sch}.{tbl}` | `{pol}` | `{roles}` | `{cmd}` | `{qual}` |")

    out = pathlib.Path("docs/privilege_matrix.md")
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Exported {out} ({len(rows)} role-object pairs evaluated, {len(policies)} RLS policies).")


if __name__ == "__main__":
    main()
