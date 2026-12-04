.PHONY: app install icon

APP := .build/TilingMac.app
-include .signing.local.mk
SIGN_IDENTITY ?= -
INSTALL_DIR ?= $(HOME)/Applications
# Homebrew builds in its own sandbox and passes --disable-sandbox here.
SWIFT_FLAGS ?=

app:
	swift build -c release $(SWIFT_FLAGS) --product TilingMac
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp AppInfo.plist "$(APP)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/AppIcon.icns"
	cp "$$(swift build -c release $(SWIFT_FLAGS) --show-bin-path)/TilingMac" "$(APP)/Contents/MacOS/TilingMac"
	codesign --force --sign "$(SIGN_IDENTITY)" "$(APP)"

install: app
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/TilingMac.app"
	ditto "$(APP)" "$(INSTALL_DIR)/TilingMac.app"

# Redraws Resources/AppIcon.icns and the preview Resources/AppIcon.png.
icon:
	swift scripts/make-icon.swift Resources/AppIcon.icns
