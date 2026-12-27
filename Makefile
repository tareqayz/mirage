# make install        build, sign, put into ~/Applications and (re)start
# make test           unit tests
# make check-clicks   ask macOS which window gets a click on the bar (needs the desktop in view)
# make icons          update the app icon list to the latest icon font
# make stop           quit the running bar

APP     := Mirage.app
BUNDLE  := .build/$(APP)
TARGET  := $(HOME)/Applications/$(APP)
# The first Apple Development certificate. With a stable signature, macOS keeps the app's
# permissions (Location, Bluetooth) from one build to the next.
IDENTITY ?= $(shell security find-identity -v -p codesigning | awk '/Apple Development/ { print $$2; exit }')
ifeq ($(strip $(IDENTITY)),)
IDENTITY := -
endif
# Lets you run who-switched in a terminal. Left alone if something else already has that name.
TOOL    := $(HOME)/.local/bin/who-switched

.PHONY: bundle install test check-clicks icons stop

bundle:
	swift build -c release
	rm -rf $(BUNDLE)
	mkdir -p $(BUNDLE)/Contents/MacOS $(BUNDLE)/Contents/Resources
	cp .build/release/Mirage $(BUNDLE)/Contents/MacOS/Mirage
	cp Support/Info.plist $(BUNDLE)/Contents/Info.plist
	cp LICENSE Support/StableBar-LICENSE Support/who-switched Support/icon_map.json $(BUNDLE)/Contents/Resources/
	@[ "$(IDENTITY)" != "-" ] || echo "No Apple Development certificate found: signing ad hoc. macOS will ask for the permissions again after each build."
	codesign --force --sign "$(IDENTITY)" $(BUNDLE)

# Moved, not copied: with two copies on disk, macOS could open the wrong one.
install: bundle stop
	mkdir -p $(HOME)/Applications
	rm -rf "$(TARGET)"
	mv $(BUNDLE) "$(TARGET)"
	@mkdir -p "$(dir $(TOOL))"
	@if [ -L "$(TOOL)" ] || [ ! -e "$(TOOL)" ]; then \
		case "$$(readlink "$(TOOL)")" in ""|"$(TARGET)"/*) ln -sfn "$(TARGET)/Contents/Resources/who-switched" "$(TOOL)";; esac; fi
	open -g "$(TARGET)"

test:
	swift test

check-clicks:
	@swift Scripts/check-clicks.swift

icons:
	curl -fsSL -o .build/icon_map.json https://github.com/kvndrsslr/sketchybar-app-font/releases/latest/download/icon_map.json
	mv .build/icon_map.json Support/icon_map.json

stop:
	@pkill -x Mirage || true
	@while pgrep -x Mirage >/dev/null; do sleep 0.1; done
