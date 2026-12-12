-- 001_schemas.sql
-- Creates the four core schemas and required PostgreSQL extensions.

CREATE SCHEMA IF NOT EXISTS core;
COMMENT ON SCHEMA core IS 'Normalized OLTP operational tables for NexStock quick-commerce.';

CREATE SCHEMA IF NOT EXISTS staging;
COMMENT ON SCHEMA staging IS 'Unconstrained ETL landing tables for raw messy CSV ingestion.';

CREATE SCHEMA IF NOT EXISTS audit;
COMMENT ON SCHEMA audit IS 'Row-level audit trail, ETL run logs, and rejected input records.';

CREATE SCHEMA IF NOT EXISTS analytics;
COMMENT ON SCHEMA analytics IS 'Star schema and materialized views for BI and OLAP reporting.';

CREATE EXTENSION IF NOT EXISTS btree_gist;
