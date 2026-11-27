.PHONY: app install

APP := .build/TilingMac.app
-include .signing.local.mk
SIGN_IDENTITY ?= -
INSTALL_DIR ?= $(HOME)/Applications

app:
	swift build -c release --product TilingMac
	mkdir -p "$(APP)/Contents/MacOS"
	cp AppInfo.plist "$(APP)/Contents/Info.plist"
	cp "$$(swift build -c release --show-bin-path)/TilingMac" "$(APP)/Contents/MacOS/TilingMac"
	codesign --force --sign "$(SIGN_IDENTITY)" "$(APP)"

install: app
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/TilingMac.app"
	ditto "$(APP)" "$(INSTALL_DIR)/TilingMac.app"
