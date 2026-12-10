APP_NAME    := tu
BUNDLE_ID   := com.tu.app
BUNDLE      := $(APP_NAME).app
BUILD_DIR   := .build/release
INSTALL_DIR := /Applications
RESOURCES   := Resources
SCREENSHOT  := /tmp/$(APP_NAME)-screenshot.png

# VERSION is the exact tag on HEAD (stripped of optional leading v) when
# tagged — keeping CI release builds deterministic across midnight rollovers —
# and defaults to YYYYMMDD-<8-char-sha> (build date + HEAD hash) otherwise.
BUILD_DATE  := $(shell date +%Y%m%d)
GIT_SHA     := $(shell git rev-parse HEAD 2>/dev/null | cut -c1-8)
GIT_SHA     := $(if $(GIT_SHA),$(GIT_SHA),unknown)
VERSION_RAW := $(shell git describe --tags --exact-match 2>/dev/null)
VERSION     := $(if $(VERSION_RAW),$(patsubst v%,%,$(VERSION_RAW)),$(BUILD_DATE)-$(GIT_SHA))
BUILD       := $(shell git rev-list --count HEAD 2>/dev/null || echo 0)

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
	rm -rf "$(BUILD_DIR)/$(BUNDLE)"
	@mkdir -p $(BUILD_DIR)/$(BUNDLE)/Contents/MacOS
	@mkdir -p $(BUILD_DIR)/$(BUNDLE)/Contents/Resources
	cp $(BUILD_DIR)/$(APP_NAME) $(BUILD_DIR)/$(BUNDLE)/Contents/MacOS/$(APP_NAME)
	cp $(RESOURCES)/Info.plist $(BUILD_DIR)/$(BUNDLE)/Contents/Info.plist
	cp LICENSE $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/LICENSE.txt
	cp THIRD_PARTY_NOTICES.md $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/
	cp -R $(RESOURCES)/Licenses $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/
	@printf 'APPL????' > $(BUILD_DIR)/$(BUNDLE)/Contents/PkgInfo
	cp $(RESOURCES)/AppIcon/tu.icns $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/tu.icns
	cp -R $(BUILD_DIR)/tu_tu.bundle $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/
	codesign --force --sign - $(BUILD_DIR)/$(BUNDLE)

install: ## Build and replace the app in /Applications
install: build
	@set -e; mkdir -p "$(INSTALL_DIR)"; \
	stage=$$(mktemp -d "$(INSTALL_DIR)/.tu-install.XXXXXX"); \
	trap 'rm -rf "$$stage"' EXIT; \
	ditto "$(BUILD_DIR)/$(BUNDLE)" "$$stage/$(BUNDLE)"; \
	codesign --verify --strict "$$stage/$(BUNDLE)"; \
	rm -rf "$(INSTALL_DIR)/$(BUNDLE)"; \
	mv "$$stage/$(BUNDLE)" "$(INSTALL_DIR)/$(BUNDLE)"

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
# --show-bin-path resolves the universal binary + resource bundle location
# (SwiftPM puts multi-arch release output under .build/apple/Products/Release,
# not .build/release like single-arch builds).
release-bundles: generate-info-plist ## Build per-arch .app bundles for release
	swift build -c release --arch arm64 --arch x86_64
	@set -e; BIN_DIR=$$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path); \
	for arch in $(RELEASE_ARCHS); do \
		app_dir=$(BUILD_DIR)/$$arch/$(BUNDLE); \
		rm -rf $$app_dir; \
		mkdir -p $$app_dir/Contents/MacOS $$app_dir/Contents/Resources; \
		lipo -thin $$arch $$BIN_DIR/$(APP_NAME) \
			-output $$app_dir/Contents/MacOS/$(APP_NAME); \
		cp $(RESOURCES)/Info.plist $$app_dir/Contents/Info.plist; \
		cp LICENSE $$app_dir/Contents/Resources/LICENSE.txt; \
		cp THIRD_PARTY_NOTICES.md $$app_dir/Contents/Resources/; \
		cp -R $(RESOURCES)/Licenses $$app_dir/Contents/Resources/; \
		printf 'APPL????' > $$app_dir/Contents/PkgInfo; \
		cp $(RESOURCES)/AppIcon/tu.icns $$app_dir/Contents/Resources/tu.icns; \
		cp -R $$BIN_DIR/tu_tu.bundle $$app_dir/Contents/Resources/; \
		codesign --force --sign - $$app_dir; \
		echo "Built $$app_dir"; \
	done

release: ## Tag and publish a GitHub Release. Usage: make release [TAG=YYYYMMDD-xxxxxxxx]
	@RELEASE_TAG="$(if $(TAG),$(TAG),$(BUILD_DATE)-$(GIT_SHA))"; \
	if ! git diff --quiet || ! git diff --cached --quiet; then \
		echo "Working tree has uncommitted changes; commit or stash before releasing."; exit 1; fi; \
	echo "$$RELEASE_TAG" | grep -Eq '^[0-9]{8}-[0-9a-f]{8}$$' || { \
		echo "Tag must look like YYYYMMDD-xxxxxxxx (e.g. 20261127-add48f9d), got: $$RELEASE_TAG"; exit 1; }; \
	if git rev-parse -q --verify "refs/tags/$$RELEASE_TAG" >/dev/null; then \
		echo "Tag $$RELEASE_TAG already exists"; exit 1; fi; \
	TARGET=$$(git symbolic-ref --short HEAD 2>/dev/null || echo HEAD); \
	git tag "$$RELEASE_TAG" && git push origin "$$RELEASE_TAG" && \
	gh release create "$$RELEASE_TAG" --target "$$TARGET" --generate-notes && \
	echo "Published $$RELEASE_TAG. The release workflow will attach tu-arm64-$$RELEASE_TAG.zip and tu-x86_64-$$RELEASE_TAG.zip."
