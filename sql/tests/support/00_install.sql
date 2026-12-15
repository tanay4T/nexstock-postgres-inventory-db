-- 00_install.sql
-- Phase 6: Installs pgTAP extension and isolated tests helper schema (never part of build).

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA public;

CREATE SCHEMA IF NOT EXISTS tests;

CREATE TABLE IF NOT EXISTS tests.fixture_ids (
  k TEXT PRIMARY KEY,
  v BIGINT NOT NULL
);

CREATE OR REPLACE FUNCTION tests.fx(p_key TEXT)
RETURNS BIGINT
LANGUAGE sql
STABLE
AS $$
  SELECT v FROM tests.fixture_ids WHERE k = p_key;
$$;

CREATE OR REPLACE FUNCTION tests.explain_json(p_sql TEXT)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
  r JSONB;
BEGIN
  EXECUTE 'EXPLAIN (FORMAT JSON) ' || p_sql INTO r;
  RETURN r::text;
END;
$$;

-- Allow restricted roles (clerk_mumbai, analyst_asha) to run pgTAP assertions and read fixture IDs
GRANT USAGE ON SCHEMA public TO PUBLIC;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO PUBLIC;
GRANT USAGE ON SCHEMA tests TO PUBLIC;
GRANT SELECT ON tests.fixture_ids TO PUBLIC;
GRANT EXECUTE ON FUNCTION tests.fx(TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION tests.explain_json(TEXT) TO PUBLIC;
