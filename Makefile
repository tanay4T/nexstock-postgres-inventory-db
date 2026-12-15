SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c

DC  := docker compose
DBX := $(DC) exec -T db
DB_USER := nexstock
DB_NAME := nexstock
PSQL := $(DBX) psql -U $(DB_USER) -d $(DB_NAME) -v ON_ERROR_STOP=1
PYTHON := python
SCALE ?= 1.0
SEED ?= 42

.PHONY: up down logs psql reset schema seed post-seed build etl dq test test-support test-sql test-data test-py docs dict bench backup restore-test help

up: ## Start database and pgAdmin containers
	$(DC) up -d --wait

down: ## Stop containers (preserve data volumes)
	$(DC) down

logs: ## Tail container logs
	$(DC) logs -f

psql: ## Open interactive psql shell
	$(DC) exec db psql -U $(DB_USER) -d $(DB_NAME)

reset: ## Destroy volumes and rebuild/start fresh database container with pgTAP
	$(DC) down -v --remove-orphans
	$(DC) up -d --build --wait

schema: ## Apply schema, constraints, functions, and ensure future partitions
	$(DBX) bash /scripts/apply_sql.sh 01_schema 02_constraints 03_functions
	$(PSQL) -c "SELECT core.ensure_partitions(CURRENT_DATE, 4);"

seed: ## Generate and COPY-load synthetic data (use SCALE=0.05 for fast CI)
	$(PYTHON) python/generate_data.py --scale $(SCALE) --seed $(SEED)

post-seed: ## Apply triggers, views, indexes, ETL, DQ/SCD2, star schema, and security (last)
	$(DBX) bash /scripts/apply_sql.sh 04_triggers 05_views 08_indexes 09_etl 10_quality 07_analytics 06_security
	$(PSQL) -c "VACUUM ANALYZE;"

build: reset schema seed post-seed ## Fresh clone to a fully built, populated, and secured database

etl: ## Generate dirty CSV and load via idempotent ETL CLI
	$(PYTHON) python/make_dirty_data.py
	$(PYTHON) python/etl.py load products data/raw/products_dirty.csv --force --max-reject-pct 80

dq: ## Run 15-rule data quality audit and print scores
	$(PYTHON) python/etl.py dq

test-support: ## Install pgTAP extension and test fixtures (never part of build)
	$(DBX) bash -c 'for f in /sql/tests/support/*.sql; do psql -U $(DB_USER) -d $(DB_NAME) -v ON_ERROR_STOP=1 -q -f "$$f"; done'

test-sql: ## Run pgTAP unit and contract suites
	$(DBX) bash -c 'pg_prove -U $(DB_USER) -d $(DB_NAME) /sql/tests/pgtap/*.sql'

test-data: ## Run pgTAP read-only reconciliation checks on seeded data
	$(DBX) bash -c 'pg_prove -U $(DB_USER) -d $(DB_NAME) /sql/tests/data/*.sql'

test-py: ## Run pytest integration, concurrency, and oversell suites
	$(PYTHON) -m pytest python/tests -v

test: test-support test-sql test-data test-py ## Run full automated test pyramid (pgTAP + pytest)

dict: ## Auto-generate docs/data_dictionary.md from database COMMENTs
	$(PYTHON) python/generate_data_dictionary.py

docs: dict ## Generate data dictionary and query library index
	$(PYTHON) python/build_query_index.py

bench: ## Run EXPLAIN ANALYZE benchmark suite and pgbench
	$(PYTHON) python/bench.py after_indexes --save-plans
	$(PYTHON) python/run_pgbench.py

backup: ## Run pg_dump + pg_basebackup inside db container
	bash scripts/backup.sh

restore-test: ## Verify pg_restore and live PITR recovery drill
	bash scripts/verify_restore.sh
	bash scripts/pitr_restore.sh

help: ## Show available make targets
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'
