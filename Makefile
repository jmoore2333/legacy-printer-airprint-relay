# Developer entry points. Everything runs in containers, so only Docker (with Compose v2) is needed;
# the exceptions are site-check (a bash script) and site-preview (Node.js).
# SPDX-License-Identifier: MIT
IMAGE ?= legacy-printer-airprint-relay:dev
PLATFORM ?=
# Linter images, pinned by version and digest so a new upstream release cannot turn CI red on its own.
# Dependabot does not see these; bump them by hand (see the wiki page Maintainers-Release-Gate).
SHELLCHECK_IMAGE ?= koalaman/shellcheck:v0.11.0@sha256:61862eba1fcf09a484ebcc6feea46f1782532571a34ed51fedf90dd25f925a8d
HADOLINT_IMAGE ?= hadolint/hadolint:v2.15.1@sha256:32dac94127fd60b7b7e3fbfc65e1383b9b5e25c9bfd7b8536de7a539fe68a12d
YAMLLINT_IMAGE ?= pipelinecomponents/yamllint:0.35.13@sha256:5ab5eb7da0ed5e606b07c1723fc8b275e925189f70ac259b26b7329cb5f8f44d
ACTIONLINT_IMAGE ?= rhysd/actionlint:1.7.12@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667
MARKDOWNLINT_IMAGE ?= davidanson/markdownlint-cli2:v0.23.3@sha256:d5f3f3f04b2e285dcbcdcd13b4454d119e273e3c393a9dabd163dba4abad526d
SHELL_SCRIPTS := $(wildcard image/rootfs/usr/local/bin/lpar-*) image/rootfs/usr/local/lib/lpar/common.sh \
	tests/e2e/run.sh $(wildcard scripts/*.sh scripts/macos/*.sh) .githooks/pre-push

.PHONY: help build build-multiarch e2e lint shellcheck hadolint yamllint actionlint compose-config \
	markdownlint site-check site-preview privacy all clean

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_-]+:.*## / {printf "  %-16s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: ## Build the image for this machine (IMAGE=..., PLATFORM=linux/amd64 to cross-build)
	docker build $(if $(PLATFORM),--platform $(PLATFORM)) -f image/Dockerfile -t $(IMAGE) .

build-multiarch: ## Build linux/amd64 + linux/arm64 with buildx (no push)
	docker buildx build --platform linux/amd64,linux/arm64 -f image/Dockerfile -t $(IMAGE) .

e2e: ## Run the end-to-end tests against IMAGE (TESTS="boot mdns" to select)
	LPAR_IMAGE=$(IMAGE) tests/e2e/run.sh $(TESTS)

lint: shellcheck hadolint yamllint actionlint compose-config markdownlint site-check ## Run all linters

shellcheck:
	docker run --rm -v "$(CURDIR):/mnt" -w /mnt $(SHELLCHECK_IMAGE) -x $(SHELL_SCRIPTS)

hadolint:
	docker run --rm -i $(HADOLINT_IMAGE) hadolint - < image/Dockerfile

yamllint:
	docker run --rm -v "$(CURDIR):/code" -w /code $(YAMLLINT_IMAGE) yamllint -c .yamllint.yml .

actionlint:
	docker run --rm -v "$(CURDIR):/repo" -w /repo $(ACTIONLINT_IMAGE)

compose-config:
	PRINTER_URI=socket://192.0.2.10:9100 docker compose -f compose.yaml config -q
	PRINTER_URI=socket://192.0.2.10:9100 docker compose -f examples/synology-portainer/compose.yaml config -q
	PRINTER_URI=socket://192.0.2.10:9100 docker compose -f examples/raspberry-pi/compose.yaml config -q
	PRINTER_URI=socket://192.0.2.10:9100 RELAY_IP=192.0.2.30 LAN_SUBNET=192.0.2.0/24 LAN_GATEWAY=192.0.2.1 \
		docker compose -f examples/macvlan/compose.yaml config -q
	E2E_ADMIN_PASSWORD=x E2E_PRINTER_URI=socket://192.0.2.10:9100 docker compose -f tests/e2e/compose.test.yaml config -q

markdownlint:
	docker run --rm -v "$(CURDIR):/workdir" $(MARKDOWNLINT_IMAGE) "**/*.md" "#node_modules"

site-check: ## Check the landing site under site/ (links, wording, static assets only)
	scripts/site-check.sh

site-preview: ## Serve the landing site at http://localhost:8788 (the one target that needs Node.js)
	cd site && npx --yes wrangler@4 dev --port 8788

privacy: ## Check for personal data / LAN details in files and history
	scripts/privacy-check.sh --history

all: lint build e2e privacy ## lint, build, e2e and privacy (CI also checks links and scans the image)

clean: ## Remove the test stack and dev image
	-E2E_ADMIN_PASSWORD=x E2E_PRINTER_URI=x docker compose -f tests/e2e/compose.test.yaml -p lpar-e2e --profile sink --profile outside down -v
	-docker image rm $(IMAGE)
