# TransfuseR development commands. Run `make help` for the list.
SHELL := /bin/bash
# Use plain docker when this user can reach the Docker daemon, sudo docker otherwise.
DOCKER ?= $(shell docker info >/dev/null 2>&1 && echo docker || echo "sudo docker")
export DOCKER
NODE_RUN = $(DOCKER) run --rm --network host -v "$(CURDIR):/repo:ro" node:22-bookworm-slim node

.PHONY: help deploy up demo demo-clean demo-admin-password down migrate generate admin-password test test-r test-api test-open-demo test-report test-import test-ui logs

help:
	@echo "make demo        start the stack, load the demo data, print the URLs and test logins"
	@echo "make demo-clean  remove all demo data (database rows and DEMO sign-in users)"
	@echo "make demo-admin-password  apply and show the password of the demo administrator, demo-admin"
	@echo "make up          start the stack without demo data"
	@echo "make deploy      rebuild and restart the web application and dashboard, with the current build in the footer"
	@echo "make down        stop the stack (data is kept)"
	@echo "make admin-password  give the first administrator, admin, a new temporary password"
	@echo "make migrate     apply db/migrations to the database"
	@echo "make generate    rebuild the generated SQL, web model and docs from model/*.csv"
	@echo "make test        R tests, API role tests and report tests (needs 'make demo' first)"
	@echo "make test-ui     browser walk-through of the demo (needs 'make demo' first)"
	@echo "make logs        follow the service logs"

deploy:
	./scripts/deploy.sh

up:
	./scripts/up.sh

demo: up
	./db/demo/load.sh
	./scripts/demo-info.sh

demo-clean:
	./db/demo/purge.sh

# The demo administrator does not use the shared demo password. For a new one: ./scripts/demo-admin-password.sh reset
demo-admin-password:
	./scripts/demo-admin-password.sh

down:
	$(DOCKER) compose down

migrate:
	./db/migrate.sh

generate:
	node db/tools/build.mjs schema

test: test-r test-api test-report test-import

# A new temporary password for the first administrator, "admin" (bundled sign-in service).
admin-password:
	./scripts/create-admin.sh reset

test-r:
	$(DOCKER) compose exec -T shiny Rscript /srv/transfuser/r/tests/testthat.R

test-api:
	$(NODE_RUN) /repo/tests/api-roles.mjs

# Only on a demo that runs with DEMO_NO_PASSWORD=1. It resets the demo data.
test-open-demo:
	$(NODE_RUN) /repo/tests/open-demo.mjs

test-report:
	./tests/report.sh

test-import:
	DOCKER="$(DOCKER)" ./tests/import.sh

test-ui:
	./tests/ui-demo.sh

logs:
	$(DOCKER) compose logs -f --tail 50
