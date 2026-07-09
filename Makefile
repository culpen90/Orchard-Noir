APP_NAME := OrchardNoir
APP_TITLE := Orchard Noir
CONFIGURATION ?= debug
BUILD_DIR := .build/$(CONFIGURATION)
APP_BUNDLE := .build/$(APP_TITLE).app
MODULE_CACHE := $(CURDIR)/.build/module-cache
SWIFT_ENV := CLANG_MODULE_CACHE_PATH="$(MODULE_CACHE)"

.PHONY: build run package app clean

build:
	$(SWIFT_ENV) swift build --disable-sandbox -c $(CONFIGURATION)

run: build
	"$(BUILD_DIR)/$(APP_NAME)"

package: build
	rm -rf "$(APP_BUNDLE)"
	mkdir -p "$(APP_BUNDLE)/Contents/MacOS" "$(APP_BUNDLE)/Contents/Resources"
	cp "$(BUILD_DIR)/$(APP_NAME)" "$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME)"
	cp "Support/OrchardNoir/Info.plist" "$(APP_BUNDLE)/Contents/Info.plist"
	chmod +x "$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME)"
	codesign --force --deep --sign - "$(APP_BUNDLE)"
	@echo "Created $(APP_BUNDLE)"

app: package
	open "$(APP_BUNDLE)"

clean:
	$(SWIFT_ENV) swift package clean
	rm -rf "$(APP_BUNDLE)" "$(MODULE_CACHE)"
