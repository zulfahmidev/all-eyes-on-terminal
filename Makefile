# AEOT — common tasks. Run `make help` for the list.
#
# Signing: set AEOT_SIGN_IDENTITY to a code-signing identity to sign the app and DMG with it
# (keeps macOS privacy permissions across rebuilds). Without it the app is signed ad-hoc.

.DEFAULT_GOAL := help
.PHONY: help build test app app-debug run dmg icon dmg-background clean

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: ## Debug build (swift build)
	swift build

test: ## Run all tests (unit tests and real zsh PTY tests)
	swift test

app: ## Release app → build/AEOT.app
	scripts/bundle.sh

app-debug: ## Debug app with the scripted DebugDriver → build/AEOT-debug.app
	CONFIG=debug scripts/bundle.sh

run: app ## Build the release app and open it
	open build/AEOT.app

dmg: ## Release disk image → build/AEOT-<version>.dmg
	scripts/make-dmg.sh

icon: ## Regenerate Resources/AppIcon.icns from scripts/make-icon.swift
	scripts/make-icon.sh

dmg-background: ## Regenerate Resources/dmg-background.tiff
	scripts/make-dmg-background.sh

clean: ## Remove build products (.build and build)
	rm -rf .build build
