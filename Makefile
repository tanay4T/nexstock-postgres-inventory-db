.PHONY: up down logs psql build schema functions seed triggers views indexes etl quality analytics security dq test dict bench backup restore-test

DB_CONTAINER := db
DB_USER := nexstock
DB_NAME := nexstock
PSQL := docker compose exec -T $(DB_CONTAINER) psql -U $(DB_USER) -d $(DB_NAME) -v ON_ERROR_STOP=1
PYTHON := python

up:
	docker compose up -d

down:
	docker compose down

logs:
	docker compose logs -f

psql:
	docker compose exec $(DB_CONTAINER) psql -U $(DB_USER) -d $(DB_NAME)

schema: up
	@until docker compose exec -T $(DB_CONTAINER) pg_isready -U $(DB_USER) -d $(DB_NAME) >/dev/null 2>&1; do sleep 1; done
	@for f in sql/01_schema/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done
	@for f in sql/02_constraints/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done

functions:
	@for f in sql/03_functions/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done

triggers:
	@for f in sql/04_triggers/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done

views:
	@for f in sql/05_views/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done

indexes:
	@for f in sql/08_indexes/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done

etl-sql:
	@for f in sql/09_etl/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done

quality:
	@for f in sql/10_quality/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done

analytics:
	@for f in sql/07_analytics/*.sql; do echo "Applying $$f..."; $(PSQL) < "$$f"; done

security:
	$(PYTHON) python/apply_security.py

# Exact Phase 5 build order: security goes LAST
build: schema functions
	@echo "Core schema & functions built. Run 'make seed' next."

seed:
	$(PYTHON) python/seed_data.py
	$(MAKE) triggers
	$(MAKE) views
	$(MAKE) indexes
	$(MAKE) etl-sql
	$(MAKE) quality
	$(MAKE) analytics
	$(MAKE) security
	$(PSQL) -c "VACUUM ANALYZE;"

etl:
	$(PYTHON) python/make_dirty_data.py
	$(PYTHON) python/etl.py load products data/raw/products_dirty.csv --force --max-reject-pct 80

dq:
	$(PYTHON) python/etl.py dq

test:
	$(PSQL) < sql/tests/day04_negative_tests.sql
	$(PSQL) < sql/tests/day09_to_14_tests.sql
	$(PSQL) < sql/tests/e2e_flow.sql
	$(PSQL) < sql/tests/day24_security_tests.sql
	$(PSQL) < sql/tests/day25_star_reconciliation.sql
	$(PSQL) < sql/tests/sanity.sql
	$(PYTHON) python/concurrency_demos.py
	$(PYTHON) -m pytest python/tests/test_etl.py -v

dict:
	$(PYTHON) python/generate_data_dictionary.py

bench:
	$(PYTHON) python/bench.py after_indexes --save-plans
	$(PYTHON) python/run_pgbench.py

backup:
	bash scripts/backup.sh

restore-test:
	bash scripts/verify_restore.sh
	bash scripts/pitr_restore.sh
