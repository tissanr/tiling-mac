.PHONY: app install

APP := .build/TilingMac.app
-include .signing.local.mk
SIGN_IDENTITY ?= -
INSTALL_DIR ?= $(HOME)/Applications
# Homebrew builds in its own sandbox and passes --disable-sandbox here.
SWIFT_FLAGS ?=

app:
	swift build -c release $(SWIFT_FLAGS) --product TilingMac
	mkdir -p "$(APP)/Contents/MacOS"
	cp AppInfo.plist "$(APP)/Contents/Info.plist"
	cp "$$(swift build -c release $(SWIFT_FLAGS) --show-bin-path)/TilingMac" "$(APP)/Contents/MacOS/TilingMac"
	codesign --force --sign "$(SIGN_IDENTITY)" "$(APP)"

install: app
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/TilingMac.app"
	ditto "$(APP)" "$(INSTALL_DIR)/TilingMac.app"
