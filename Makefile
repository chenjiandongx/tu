APP_NAME = tu
BUNDLE_ID = com.tu.app
BUNDLE = $(APP_NAME).app
BUILD_DIR = .build/release
INSTALL_DIR = /Applications
RESOURCES = Resources

.PHONY: build install dev dev-reload test clean bundle

build: bundle

bundle:
	swift build -c release
	@mkdir -p $(BUILD_DIR)/$(BUNDLE)/Contents/MacOS
	@mkdir -p $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/Icons
	cp $(BUILD_DIR)/$(APP_NAME) $(BUILD_DIR)/$(BUNDLE)/Contents/MacOS/$(APP_NAME)
	cp $(RESOURCES)/Info.plist $(BUILD_DIR)/$(BUNDLE)/Contents/Info.plist
	@printf 'APPL????' > $(BUILD_DIR)/$(BUNDLE)/Contents/PkgInfo
	cp Sources/tu/Resources/Icons/*.svg $(BUILD_DIR)/$(BUNDLE)/Contents/Resources/Icons/
	@echo "Built: $(BUILD_DIR)/$(BUNDLE)"

install: build
	cp -R $(BUILD_DIR)/$(BUNDLE) $(INSTALL_DIR)/
	@echo "Installed to $(INSTALL_DIR)/$(BUNDLE)"

dev:
	swift build && ./.build/debug/$(APP_NAME)

test:
	swift test

dev-reload: install
	-killall "$(APP_NAME)" 2>/dev/null
	sleep 1
	open -a $(APP_NAME)

clean:
	swift package clean
	rm -rf .build
