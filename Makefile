.PHONY: up down logs psql build indexes seed test dict bench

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

build: up
	@until docker compose exec -T $(DB_CONTAINER) pg_isready -U $(DB_USER) -d $(DB_NAME) >/dev/null 2>&1; do sleep 1; done
	@for f in sql/01_schema/*.sql; do \
		echo "Applying $$f..."; \
		$(PSQL) < "$$f"; \
	done

indexes:
	@for f in sql/02_constraints/*.sql; do \
		echo "Applying $$f..."; \
		$(PSQL) < "$$f"; \
	done

seed:
	$(PYTHON) python/seed_data.py
	$(MAKE) indexes
	$(PSQL) -c "ANALYZE;"

test:
	$(PSQL) < sql/tests/day04_negative_tests.sql
	$(PSQL) < sql/tests/sanity.sql

dict:
	$(PYTHON) python/generate_data_dictionary.py

bench:
	@echo "Planned for Phase 4 (Days 16-20): run EXPLAIN ANALYZE benchmark queries."
