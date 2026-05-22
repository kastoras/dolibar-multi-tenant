DOLI_VERSION ?= 23.0.2
PHP_VERSION  ?= php8.2
IMAGE_REPO   ?= myorg
IMAGE_TAG     = $(IMAGE_REPO)/dolibarr-multi-tenant:$(DOLI_VERSION)
COMPOSE       = docker compose --env-file .env

.PHONY: build push release up down restart logs shell db-shell clean help

## build      Build the image for a specific Dolibarr version (default: 23.0.2)
##            Usage: make build DOLI_VERSION=20.0.0
##                   make build DOLI_VERSION=19.0.0 PHP_VERSION=   # for versions without PHP tag
build:
	docker build \
	  --build-arg DOLI_VERSION=$(DOLI_VERSION) \
	  --build-arg PHP_VERSION=$(PHP_VERSION) \
	  -t $(IMAGE_TAG) \
	  .

## push       Push the built image to Docker Hub
push:
	docker push $(IMAGE_TAG)

## release    Build and push in one step
release: build push

## up         Start all services (builds image if not present)
up:
	$(COMPOSE) up -d --build

## down       Stop all services
down:
	$(COMPOSE) down

## restart    Restart Dolibarr container only (picks up conf changes)
restart:
	$(COMPOSE) restart dolibarr

## logs       Tail Dolibarr logs
logs:
	$(COMPOSE) logs -f dolibarr

## shell      Open a bash shell inside the running Dolibarr container
shell:
	$(COMPOSE) exec dolibarr bash

## db-shell   Open a MariaDB CLI for the default tenant database
db-shell:
	$(COMPOSE) exec mariadb mariadb \
	  -u "$${DOLI_DB_USER:-dolibarr}" \
	  -p"$${DOLI_DB_PASSWORD:-changeme}" \
	  "$${DOLI_DB_NAME:-dolibarr}"

## clean      Stop services and DELETE all volumes (DESTRUCTIVE — wipes data)
clean:
	$(COMPOSE) down -v

## unlock-install   Remove install.lock so the Dolibarr wizard can run again
##                  Use for: dev reset, or after creating a new tenant's documents dir.
##                  Usage: make unlock-install
##                         make unlock-install TENANT=client_acme  (tenant subdir)
unlock-install:
	@if [ -n "$(TENANT)" ]; then \
	  LOCK_PATH="$${DOCUMENTS_HOST_PATH:-./data/documents}/$(TENANT)/install.lock"; \
	else \
	  LOCK_PATH="$${DOCUMENTS_HOST_PATH:-./data/documents}/install.lock"; \
	fi; \
	rm -f "$$LOCK_PATH" && echo "Removed $$LOCK_PATH — visit /install/ to run the wizard."

## new-tenant  Create the documents directory for a new tenant (sets correct ownership)
##             Usage: make new-tenant TENANT=client_acme
new-tenant:
	@test -n "$(TENANT)" || (echo "Usage: make new-tenant TENANT=client_name"; exit 1)
	mkdir -p "$${DOCUMENTS_HOST_PATH:-./data/documents}/$(TENANT)"
	$(COMPOSE) exec dolibarr chown www-data:www-data \
	  "$${DOLI_DATA_ROOT:-/var/www/documents}/$(TENANT)"
	@echo "Created documents dir for tenant '$(TENANT)'"
	@echo "Next: configure the reverse proxy, then visit the tenant domain at /install/"

## help       Show this help message
help:
	@grep -E '^##' Makefile | sed 's/^## //'
