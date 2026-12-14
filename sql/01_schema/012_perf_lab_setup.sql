-- 012_perf_lab_setup.sql
-- Phase 4 setup: pg_stat_statements extension and scratch lab schema for performance/concurrency demos.

CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

CREATE SCHEMA IF NOT EXISTS lab;
COMMENT ON SCHEMA lab IS 'Scratch tables for Phase 4 BRIN, MVCC bloat, isolation, and deadlock demos.';
