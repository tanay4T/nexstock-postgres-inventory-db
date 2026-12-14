.PHONY: up down logs psql build indexes views functions triggers seed test dict bench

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
	@for f in sql/02_constraints/*.sql; do \
		echo "Applying $$f..."; \
		$(PSQL) < "$$f"; \
	done

indexes:
	@for f in sql/08_indexes/*.sql; do \
		echo "Applying $$f..."; \
		$(PSQL) < "$$f"; \
	done

views:
	@for f in sql/05_views/*.sql; do \
		echo "Applying $$f..."; \
		$(PSQL) < "$$f"; \
	done

functions:
	@for f in sql/03_functions/*.sql; do \
		echo "Applying $$f..."; \
		$(PSQL) < "$$f"; \
	done

triggers:
	@for f in sql/04_triggers/*.sql; do \
		echo "Applying $$f..."; \
		$(PSQL) < "$$f"; \
	done

# Build order rule: bulk seed BEFORE secondary indexes and triggers so stock_levels isn't double-counted.
seed:
	$(PYTHON) python/seed_data.py
	$(MAKE) indexes
	$(MAKE) views
	$(MAKE) functions
	$(MAKE) triggers
	$(PSQL) -c "VACUUM ANALYZE;"

test:
	$(PSQL) < sql/tests/day04_negative_tests.sql
	$(PSQL) < sql/tests/day09_to_14_tests.sql
	$(PSQL) < sql/tests/e2e_flow.sql
	$(PSQL) < sql/tests/sanity.sql
	$(PYTHON) python/concurrency_demos.py

dict:
	$(PYTHON) python/generate_data_dictionary.py

bench:
	$(PYTHON) python/bench.py after_indexes --save-plans
	$(PYTHON) python/run_pgbench.py
