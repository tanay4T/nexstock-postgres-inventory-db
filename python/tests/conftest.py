"""
Session-scoped throwaway PostgreSQL clone fixture so pytest integration tests
never mutate the live nexstock database.
"""

from __future__ import annotations

import os
import pathlib
import subprocess
import sys
import uuid
from urllib.parse import urlparse, urlunparse

from dotenv import load_dotenv
import psycopg
from psycopg import sql
import pytest

load_dotenv()

ROOT = pathlib.Path(__file__).resolve().parents[2]
BASE_DSN = os.getenv(
    "DATABASE_URL",
    os.getenv("NEXSTOCK_DSN", "postgresql://nexstock:nexstock_dev@localhost:5432/nexstock"),
)


def _dsn_for_db(base_dsn: str, db_name: str) -> str:
    parsed = urlparse(base_dsn)
    return urlunparse(parsed._replace(path=f"/{db_name}"))


@pytest.fixture(scope="session")
def test_dsn() -> str:
    admin_dsn = os.getenv("ADMIN_DSN", _dsn_for_db(BASE_DSN, "postgres"))
    template_db = urlparse(BASE_DSN).path.lstrip("/") or "nexstock"
    clone_name = f"nx_test_{uuid.uuid4().hex[:8]}"

    with psycopg.connect(admin_dsn, autocommit=True) as conn:
        # Terminate any lingering idle connections to the template before cloning
        conn.execute(
            """
            SELECT pg_terminate_backend(pid)
            FROM pg_stat_activity
            WHERE datname = %s AND pid <> pg_backend_pid()
            """,
            (template_db,),
        )
        conn.execute(
            sql.SQL("CREATE DATABASE {} TEMPLATE {}").format(
                sql.Identifier(clone_name),
                sql.Identifier(template_db),
            )
        )

    clone_dsn = _dsn_for_db(BASE_DSN, clone_name)
    try:
        # Ensure pgTAP support & fixture helpers exist even if pytest runs before make test-support
        with psycopg.connect(clone_dsn, autocommit=True) as conn:
            has_fx = conn.execute("SELECT to_regclass('tests.fixture_ids') IS NOT NULL").fetchone()[0]
            if not has_fx:
                for p in sorted((ROOT / "sql" / "tests" / "support").glob("*.sql")):
                    conn.execute(p.read_text(encoding="utf-8"))
        yield clone_dsn
    finally:
        with psycopg.connect(admin_dsn, autocommit=True) as conn:
            conn.execute(
                sql.SQL("DROP DATABASE IF EXISTS {} WITH (FORCE)").format(sql.Identifier(clone_name))
            )


@pytest.fixture()
def run_etl_cli(test_dsn: str):
    def _run(*args: str) -> subprocess.CompletedProcess:
        env = os.environ.copy()
        env["DATABASE_URL"] = test_dsn
        env["NEXSTOCK_DSN"] = test_dsn
        return subprocess.run(
            [sys.executable, str(ROOT / "python" / "etl.py"), *args],
            capture_output=True,
            text=True,
            env=env,
        )

    return _run
