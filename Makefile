APP_NAME    := tu
BUNDLE_ID   := com.tu.app
BUNDLE      := $(APP_NAME).app
BUILD_DIR   := .build/release
INSTALL_DIR := /Applications
RESOURCES   := Resources
SCREENSHOT  := /tmp/$(APP_NAME)-screenshot.png

# VERSION is the exact tag on HEAD (stripped of leading v), accepting any shape
# (SemVer or date-sha). Falls back to 0.0.0 when HEAD is not on a tag, so dev
# builds between releases stay unambiguous.
VERSION_RAW := $(shell git describe --tags --exact-match 2>/dev/null)
VERSION     := $(if $(VERSION_RAW),$(patsubst v%,%,$(VERSION_RAW)),0.0.0)
BUILD       := $(shell git rev-list --count HEAD 2>/dev/null || echo 0)
GIT_SHA     := $(shell git rev-parse --short HEAD 2>/dev/null || echo unknown)

.PHONY: help build install dev reload test check clean \
        lint kill restart status dropdb screenshot sync-pricing generate-info-plist \
        release release-bundles

help: ## Show available targets
	@echo ""
	@echo "  $(APP_NAME) — available targets:"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "    %-14s %s\n", $$1, $$2}'
	@echo ""

# ── Build ──

build: ## Release build → .app bundle
build: bundle

bundle: generate-info-plist
	swift build -c release
	@mkdir -p $(BUILD_DIR)/$(BUNDLE)/Contents/MacOS
	@mkdir -p $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/Icons
	cp $(BUILD_DIR)/$(APP_NAME) $(BUILD_DIR)/$(BUNDLE)/Contents/MacOS/$(APP_NAME)
	cp $(RESOURCES)/Info.plist $(BUILD_DIR)/$(BUNDLE)/Contents/Info.plist
	cp LICENSE $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/LICENSE.txt
	@printf 'APPL????' > $(BUILD_DIR)/$(BUNDLE)/Contents/PkgInfo
	cp $(RESOURCES)/AppIcon/tu.icns $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/tu.icns
	cp Sources/tu/Resources/Icons/*.svg $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/Icons/
	cp Sources/tu/Resources/ModelNameRules.json $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/
	cp Sources/tu/Resources/Pricing.json $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/
	codesign --force --sign - $(BUILD_DIR)/$(BUNDLE)

install: ## Build and copy to /Applications
install: build
	cp -R $(BUILD_DIR)/$(BUNDLE) $(INSTALL_DIR)/

dev: ## Debug build and run
	swift build && ./.build/debug/$(APP_NAME)

reload: ## Kill → rebuild → install → relaunch
reload: install
	-killall "$(APP_NAME)" 2>/dev/null || true
	@sleep 1
	@open -a $(APP_NAME)

clean: ## Remove build artifacts
	swift package clean
	rm -rf .build

# ── Test ──

test: ## Run tests
	swift test

check: ## Run lint + tests + build (pre-push validation)
	swiftlint lint --strict
	$(MAKE) test build

# ── Lint ──

lint: ## Auto-fix style violations
	swiftlint --fix --format

# ── Operations ──

kill: ## Kill the running app
	@killall "$(APP_NAME)" 2>/dev/null && echo "Killed $(APP_NAME)" || echo "$(APP_NAME) not running"

restart: ## Restart the app
	@killall "$(APP_NAME)" 2>/dev/null || true
	@sleep 1
	@open -a $(APP_NAME)

status: ## Check if the app is running
	@pgrep -x "$(APP_NAME)" > /dev/null 2>&1 \
		&& echo "● $(APP_NAME) running (PID $$(pgrep -x "$(APP_NAME)"))" \
		|| echo "○ $(APP_NAME) not running"

dropdb: ## Drop the cache database (kill → delete → relaunch)
	@killall "$(APP_NAME)" 2>/dev/null || true
	@sleep 1
	@D="$$HOME/Library/Application Support/$(APP_NAME)"; \
		rm -f "$$D/cache.db" "$$D/cache.db-wal" "$$D/cache.db-shm"; \
		echo "Dropped cache.db"
	@open -a $(APP_NAME)

# ── UI Testing ──

screenshot: ## Open popover and capture screenshot
	@pgrep -x "$(APP_NAME)" > /dev/null 2>&1 || { open -a $(APP_NAME); sleep 3; }
	@BOUNDS=$$(osascript -e 'tell application "System Events" to tell process "$(APP_NAME)"' \
		-e 'click menu bar item 1 of menu bar 2' \
		-e 'delay 0.5' \
		-e 'set p to position of window 1' \
		-e 'set s to size of window 1' \
		-e 'return (item 1 of p as text) & "," & (item 2 of p as text) & "," & (item 1 of s as text) & "," & (item 2 of s as text)' \
		-e 'end tell') && screencapture -R "$$BOUNDS" -x $(SCREENSHOT) && echo "Screenshot: $(SCREENSHOT)"

# ── Pricing ──

PRICING_FILE := Sources/tu/Resources/Pricing.json

sync-pricing: ## Refresh Pricing.json from OpenRouter API (merge mode)
	@python3 scripts/sync_pricing.py $(PRICING_FILE)

generate-info-plist:
	sed -e 's/__VERSION__/$(VERSION)/g' -e 's/__BUILD__/$(BUILD)/g' \
		-e 's/__GIT_SHA__/$(GIT_SHA)/g' \
		$(RESOURCES)/Info.plist.template > $(RESOURCES)/Info.plist

# ── Release ──

RELEASE_ARCHS := arm64 x86_64

# Build a universal binary once, then split into per-arch .app bundles via
# lipo -thin. Cheaper than two separate swift build invocations and produces
# standalone single-arch .apps suitable for separate release zips.
# --show-bin-path resolves the universal binary location (SwiftPM puts
# multi-arch release output under .build/apple/Products/Release, not
# .build/release like single-arch builds).
release-bundles: generate-info-plist ## Build per-arch .app bundles for release
	swift build -c release --arch arm64 --arch x86_64
	@BIN_DIR=$$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path); \
	for arch in $(RELEASE_ARCHS); do \
		app_dir=$(BUILD_DIR)/tu-$$arch.app; \
		rm -rf $$app_dir; \
		mkdir -p $$app_dir/Contents/MacOS $$app_dir/Contents/Resources/Icons; \
		lipo -thin $$arch $$BIN_DIR/$(APP_NAME) \
			-output $$app_dir/Contents/MacOS/$(APP_NAME); \
		cp $(RESOURCES)/Info.plist $$app_dir/Contents/Info.plist; \
		cp LICENSE $$app_dir/Contents/Resources/LICENSE.txt; \
		printf 'APPL????' > $$app_dir/Contents/PkgInfo; \
		cp $(RESOURCES)/AppIcon/tu.icns $$app_dir/Contents/Resources/tu.icns; \
		cp Sources/tu/Resources/Icons/*.svg $$app_dir/Contents/Resources/Icons/; \
		cp Sources/tu/Resources/ModelNameRules.json $$app_dir/Contents/Resources/; \
		cp Sources/tu/Resources/Pricing.json $$app_dir/Contents/Resources/; \
		codesign --force --sign - $$app_dir; \
		echo "Built $$app_dir"; \
	done

# `make release v1.2.3` — Make passes v1.2.3 as a second goal. We pull it out
# of MAKECMDGOALS and the v% stub below absorbs it so Make doesn't try to
# build it as a real target.
release: ## Tag and publish a GitHub Release. Usage: make release vX.Y.Z
	@TAG="$(word 2,$(MAKECMDGOALS))"; \
	if [ -z "$$TAG" ]; then echo "Usage: make release vX.Y.Z"; exit 1; fi; \
	echo "$$TAG" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$$' || { \
		echo "Tag must look like vX.Y.Z (e.g. v1.2.3), got: $$TAG"; exit 1; }; \
	if git rev-parse -q --verify "refs/tags/$$TAG" >/dev/null; then \
		echo "Tag $$TAG already exists"; exit 1; fi; \
	TARGET=$$(git symbolic-ref --short HEAD 2>/dev/null || echo HEAD); \
	git tag "$$TAG" && git push origin "$$TAG" && \
	gh release create "$$TAG" --target "$$TARGET" --generate-notes && \
	echo "Published $$TAG. The release workflow will attach tu-$$TAG.zip."

# Absorb the vX.Y.Z positional argument so Make doesn't try to build it as a
# target. Scoped to v* so unrelated typos still error normally.
v%:
	@:
