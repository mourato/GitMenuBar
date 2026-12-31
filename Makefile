.PHONY: help build build-release runtime-smoke test test-focused test-runner test-validate lint test-hygiene lint-changed lint-swift lint-fix check-preview agent-check validate validate-lane validate-lane-command validate-release-touch guidance-check install-app dmg setup-self-signed-cert clean setup

PROJECT_DIR := $(shell pwd)
AGENT_CONFIG_HOME ?= $(HOME)/.agents
VALIDATE_LANE ?= $(AGENT_CONFIG_HOME)/scripts/validate-lane
VALIDATE_BASE ?= $(shell git merge-base origin/main HEAD 2>/dev/null || git rev-parse HEAD^)
VALIDATE_TARGET ?= validate
TEST_FILTER ?=
TEST_PARALLEL ?=
TEST_WORKERS ?=

help:
	@echo "GitMenuBar Development Commands"
	@echo "==============================="
	@echo "make build         Build Debug app"
	@echo "make build-release Build Release app"
	@echo "make runtime-smoke Launch with persisted window defaults and verify stability"
	@echo "make test          Run XCTest suite (TEST_FILTER=... for one target)"
	@echo "make test-focused  Run one XCTest target (TEST_FILTER=... required)"
	@echo "make test-runner   Run test runner regression harness"
	@echo "make test-validate Run validate gate regression harness"
	@echo "make lint          Run SwiftFormat/SwiftLint checks"
	@echo "make lint-changed  Lint only files changed since HEAD"
	@echo "make lint-fix      Auto-fix format/lint issues"
	@echo "make check-preview Check changed UI files for SwiftUI preview coverage"
	@echo "make agent-check   Lint changed Swift files and build Debug app"
	@echo "make validate      Publication gate: full lint, Debug build, tests"
	@echo "make validate-lane Run target through the global baseline/artifact gate"
	@echo "make validate-release-touch Flag preview/doubles touch needing Release build"
	@echo "make guidance-check Validate agent guidance, plans, and skill references"
	@echo "make install-app   Build Release and replace the installed app interactively"
	@echo "make dmg           Build and package DMG"
	@echo "make setup-self-signed-cert Create/import legacy self-signed cert"
	@echo "make clean         Remove generated artifacts"
	@echo "make setup         Install local dev dependencies"

build:
	@./scripts/run-build.sh --configuration Debug

build-release:
	@./scripts/run-build.sh --configuration Release

runtime-smoke:
	@./scripts/runtime-smoke.sh

test:
	@TEST_PARALLEL="$(TEST_PARALLEL)" TEST_WORKERS="$(TEST_WORKERS)" TEST_FILTER="$(TEST_FILTER)" ./scripts/run-tests-xcode.sh

test-focused:
	@test -n "$(strip $(TEST_FILTER))" || { echo "TEST_FILTER is required, e.g. TEST_FILTER=GitMenuBarTests/SomeTests" >&2; exit 2; }
	@TEST_PARALLEL="$(TEST_PARALLEL)" TEST_WORKERS="$(TEST_WORKERS)" TEST_FILTER="$(TEST_FILTER)" $(MAKE) test

test-runner:
	@./scripts/test-runner-tests.sh

test-validate:
	@./scripts/validate-tests-tests.sh

TEST_HYGIENE := $(or $(AGENT_CONFIG_HOME),$(HOME)/.agents)/skills/test-hygiene/scripts/check-swift-tests.py

test-hygiene:
	@python3 "$(TEST_HYGIENE)" --baseline .test-hygiene-baseline GitMenuBarTests

# -k runs both checks to the end so one pass reports all failures.
lint:
	@$(MAKE) --no-print-directory -k test-hygiene lint-swift

lint-swift:
	@./scripts/lint.sh

lint-changed:
	@FILES=$$(./scripts/changed-swift-files.sh); \
	if [ -z "$$FILES" ]; then \
		echo "No changed Swift files to lint"; \
	else \
		./scripts/lint.sh $$FILES; \
	fi

check-preview:
	@./scripts/check-preview.sh

agent-check: lint-changed build

validate:
	@$(MAKE) --no-print-directory lint
	@$(MAKE) --no-print-directory build
	@TEST_PARALLEL="$(TEST_PARALLEL)" TEST_WORKERS="$(TEST_WORKERS)" ./scripts/validate-tests.sh

validate-lane:
	@set -eu; \
		artifact_parent="$(PROJECT_DIR)/.xcode-build"; \
		parent_existed=0; \
		if [ -e "$$artifact_parent" ] || [ -L "$$artifact_parent" ]; then parent_existed=1; fi; \
		mkdir -p "$$artifact_parent"; \
		derived_data="$$(mktemp -d "$$artifact_parent/validate-lane.XXXXXX")"; \
		cleanup() { \
			rm -rf "$$derived_data"; \
			if [ "$$parent_existed" -eq 0 ]; then rmdir "$$artifact_parent" 2>/dev/null || true; fi; \
		}; \
		trap cleanup EXIT; \
		$(VALIDATE_LANE) --repo "$(PROJECT_DIR)" --base "$(VALIDATE_BASE)" --artifacts "$$derived_data/Build" -- $(MAKE) validate-lane-command VALIDATE_DERIVED_DATA_PATH="$$derived_data" VALIDATE_TARGET="$(VALIDATE_TARGET)" TEST_FILTER="$(TEST_FILTER)" TEST_PARALLEL="$(TEST_PARALLEL)" TEST_WORKERS="$(TEST_WORKERS)"

validate-lane-command:
	@set -eu; \
		derived_data="$(VALIDATE_DERIVED_DATA_PATH)"; \
		[ -n "$$derived_data" ] || { echo "VALIDATE_DERIVED_DATA_PATH is required" >&2; exit 2; }; \
		cleanup() { rm -rf "$$derived_data"; }; \
		trap cleanup EXIT; \
		VALIDATE_DERIVED_DATA_PATH="$$derived_data" TEST_PARALLEL="$(TEST_PARALLEL)" TEST_WORKERS="$(TEST_WORKERS)" $(MAKE) "$(VALIDATE_TARGET)" TEST_FILTER="$(TEST_FILTER)"

validate-release-touch:
	@./scripts/check-release-preview-touch.sh

guidance-check:
	@./scripts/validate-agent-guidance.sh
	@"$${AGENT_CONFIG_HOME:-$$HOME/.agents}/scripts/check-skill-references.sh" --project "$(CURDIR)"

install-app:
	@./scripts/build-and-run.sh

lint-fix:
	@./scripts/lint-fix.sh

dmg:
	@./scripts/create-dmg.sh

setup-self-signed-cert:
	@./scripts/setup-self-signed-cert.sh

clean:
	@rm -rf "$(PROJECT_DIR)/.xcode-build" "$(PROJECT_DIR)/.xcode-build-tests" "$(PROJECT_DIR)/dist"
	@echo "Clean complete"

setup:
	@echo "Installing SwiftLint..."
	@brew install swiftlint || true
	@echo "Installing SwiftFormat..."
	@brew install swiftformat || true
	@echo "Setup complete"
