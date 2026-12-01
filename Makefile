# ledger-core: the ledger's persistence layer (a library) and its command-line tools.
# Follows the Makefile standard: llm-agent-framework/library/makefile/instructions.md.
#
#   make help       list the targets
#   make build      compile every package; the tools go to build/, and build/.built records the commit
#   make clean      remove build/
#   make test       vet and the whole suite against SQLite (seconds)
#   make install    clean, build and test; a library has nothing to install
#   make deploy     clean, build and test; a library has nothing to deploy
#   make test-pg    the same suite against a throwaway PostgreSQL in Podman, then remove it
#   make pg-up      start the throwaway server by hand (and leave it running)
#   make pg-down    remove it
#
# The throwaway server listens on loopback only and keeps its data in memory. It runs
# the same PostgreSQL major version as the production host.

SHELL     := /bin/sh
BUILD_DIR := build
TOOLS     := $(notdir $(patsubst %/,%,$(wildcard cmd/*/)))

PG_NAME  := ledgercore-pg-test
PG_PORT  := 54329
PG_IMAGE := docker.io/library/postgres:17.11
PG_DSN   := postgres://ledger:ledgertest@127.0.0.1:$(PG_PORT)/ledger_test?sslmode=disable

.DEFAULT_GOAL := help

.PHONY: help
help: ## list the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_.-]+:.*## / {printf "  %-10s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

.PHONY: build
build: ## compile every package; put the command-line tools in build/
	@mkdir -p "$(BUILD_DIR)"
	go build ./...
	@for t in $(TOOLS); do go build -o "$(BUILD_DIR)/$$t" "./cmd/$$t" || exit 1; done
	@printf '%s %s\n' "$$(git rev-parse --short HEAD 2>/dev/null || echo unknown)" "$$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$(BUILD_DIR)/.built"
	@echo "built $(words $(TOOLS)) tools in $(BUILD_DIR)/"

.PHONY: clean
clean: ## remove build/
	rm -rf "$(BUILD_DIR)"

.PHONY: test
test: ## vet and test against SQLite
	go vet ./...
	go test -count=1 ./...

.PHONY: install
install: clean build test ## nothing to install: this is a library (the tools in build/ are run from there)
	@echo "install: ledger-core is a library; nothing to install. The tools are in $(BUILD_DIR)/."

.PHONY: deploy
deploy: clean build test ## nothing to deploy: this is a library
	@echo "deploy: ledger-core is a library; nothing to deploy."

.PHONY: pg-up
pg-up: ## start a throwaway PostgreSQL and wait until it accepts connections
	-podman rm -f $(PG_NAME) >/dev/null 2>&1
	podman run -d --name $(PG_NAME) -p 127.0.0.1:$(PG_PORT):5432 \
		-e POSTGRES_USER=ledger -e POSTGRES_PASSWORD=ledgertest -e POSTGRES_DB=ledger_test \
		--tmpfs /var/lib/postgresql/data:rw $(PG_IMAGE) >/dev/null
	@echo "waiting for PostgreSQL..."
	@i=0; until podman exec $(PG_NAME) pg_isready -h 127.0.0.1 -U ledger -d ledger_test >/dev/null 2>&1; do \
		i=$$((i+1)); [ $$i -gt 60 ] && { echo "PostgreSQL did not start"; exit 1; }; sleep 1; done
	@echo "PostgreSQL is up on 127.0.0.1:$(PG_PORT)"

.PHONY: pg-down
pg-down: ## remove the throwaway PostgreSQL
	-podman rm -f $(PG_NAME) >/dev/null 2>&1

.PHONY: test-pg
test-pg: pg-up ## the whole suite against PostgreSQL, then remove the server; the exit status is the tests'
	LEDGERCORE_TEST_PG='$(PG_DSN)' go test -count=1 ./ledgercore; status=$$?; $(MAKE) --no-print-directory pg-down; exit $$status
