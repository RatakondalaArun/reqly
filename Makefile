# Reqly developer tasks. Flutter is pinned by .fvmrc; run `fvm install` once.

FLUTTER := $(CURDIR)/.fvm/flutter_sdk/bin/flutter
DART    := $(CURDIR)/.fvm/flutter_sdk/bin/dart
APP     := apps/reqly_app
CORE    := packages/reqly_core
UI      := packages/reqly_ui

# Desktop target for run/build: macos, windows or linux.
DEVICE ?= macos

.DEFAULT_GOAL := help

.PHONY: help get format format-check analyze test test-core test-ui test-app gen gen-watch changelog \
        check run gallery build clean integration perf bench dmg screenshots

help: ## List targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

get: ## Resolve workspace dependencies
	$(FLUTTER) pub get

DART_SRC := packages $(APP)/lib $(APP)/test $(APP)/integration_test $(APP)/test_driver $(APP)/screenshots tool

format: ## Format all Dart code
	$(DART) format $(DART_SRC)

format-check: ## Fail if any file needs formatting
	$(DART) format --output=none --set-exit-if-changed $(DART_SRC)

analyze: ## Analyze the whole workspace
	$(FLUTTER) analyze

test-core: ## Test reqly_core
	cd $(CORE) && $(DART) test

test-ui: ## Test reqly_ui
	cd $(UI) && $(FLUTTER) test

test-app: ## Test reqly_app
	cd $(APP) && $(FLUTTER) test

test: test-core test-ui test-app ## Run every test suite

gen: ## Regenerate Drift code after schema changes
	cd $(APP) && $(DART) run build_runner build

changelog: ## Copy CHANGELOG.md into the app's assets (a test checks they match)
	cp CHANGELOG.md $(APP)/assets/CHANGELOG.md

gen-watch: ## Regenerate Drift code on change
	cd $(APP) && $(DART) run build_runner watch

check: format-check analyze test ## Format check, analyze and test (CI gate)

run: ## Run the app (DEVICE=macos|windows|linux)
	cd $(APP) && $(FLUTTER) run -d $(DEVICE)

gallery: ## Run the reqly_ui widget gallery
	cd $(UI)/example && $(FLUTTER) run -d $(DEVICE)

build: ## Release build for DEVICE
	cd $(APP) && $(FLUTTER) build $(DEVICE) --release

integration: ## End-to-end flows in the real app on DEVICE (CI runs all three OSes)
	cd $(APP) && $(FLUTTER) test integration_test/flows_test.dart -d $(DEVICE)

perf: ## Frame timings: 5,000-request tree and a 20 MB JSON body (profile mode)
	cd $(APP) && $(FLUTTER) drive --profile -d $(DEVICE) --driver test_driver/perf_driver.dart \
		--target integration_test/perf_tree_test.dart
	cd $(APP) && $(FLUTTER) drive --profile -d $(DEVICE) --driver test_driver/perf_driver.dart \
		--target integration_test/perf_body_test.dart

bench: build ## Startup time and idle memory of the release build (build/bench/startup.json)
	$(DART) run tool/bench.dart

screenshots: ## README screenshots in docs/screenshots (headless, seeded data)
	cd $(APP) && $(FLUTTER) test screenshots

VERSION := $(shell sed -nE 's/^version:[[:space:]]*([^+[:space:]]+).*/\1/p' $(APP)/pubspec.yaml)

dmg: ## macOS disk image in dist/ from a release build
	cd $(APP) && $(FLUTTER) build macos --release
	packaging/macos/make_dmg.sh $(VERSION) dist

clean: ## Remove build outputs
	cd $(APP) && $(FLUTTER) clean
	cd $(UI)/example && $(FLUTTER) clean
	rm -rf $(CORE)/.dart_tool
