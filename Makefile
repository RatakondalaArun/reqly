# Reqly developer tasks. Flutter is pinned by .fvmrc; run `fvm install` once.

FLUTTER := $(CURDIR)/.fvm/flutter_sdk/bin/flutter
DART    := $(CURDIR)/.fvm/flutter_sdk/bin/dart
APP     := apps/reqly_app
CORE    := packages/reqly_core
UI      := packages/reqly_ui

# Desktop target for run/build: macos, windows or linux.
DEVICE ?= macos

.DEFAULT_GOAL := help

.PHONY: help get format format-check analyze test test-core test-ui test-app gen gen-watch \
        check run gallery build clean

help: ## List targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

get: ## Resolve workspace dependencies
	$(FLUTTER) pub get

format: ## Format all Dart code
	$(DART) format packages $(APP)/lib $(APP)/test

format-check: ## Fail if any file needs formatting
	$(DART) format --output=none --set-exit-if-changed packages $(APP)/lib $(APP)/test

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

gen-watch: ## Regenerate Drift code on change
	cd $(APP) && $(DART) run build_runner watch

check: format-check analyze test ## Format check, analyze and test (CI gate)

run: ## Run the app (DEVICE=macos|windows|linux)
	cd $(APP) && $(FLUTTER) run -d $(DEVICE)

gallery: ## Run the reqly_ui widget gallery
	cd $(UI)/example && $(FLUTTER) run -d $(DEVICE)

build: ## Release build for DEVICE
	cd $(APP) && $(FLUTTER) build $(DEVICE) --release

clean: ## Remove build outputs
	cd $(APP) && $(FLUTTER) clean
	cd $(UI)/example && $(FLUTTER) clean
	rm -rf $(CORE)/.dart_tool
