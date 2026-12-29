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
# Lets you run these in a terminal. A name that something else already has is left alone.
TOOLS   := mirage who-switched
BIN     := $(HOME)/.local/bin

.PHONY: bundle install test check-clicks icons stop

bundle:
	swift build -c release
	rm -rf $(BUNDLE)
	mkdir -p $(BUNDLE)/Contents/MacOS $(BUNDLE)/Contents/Resources $(BUNDLE)/Contents/Frameworks
	clang -dynamiclib -fobjc-arc -Wall -O2 -mmacosx-version-min=27.0 -arch arm64 -arch arm64e -framework Foundation \
		-o $(BUNDLE)/Contents/Frameworks/libNowPlaying.dylib Support/NowPlaying/NowPlaying.m
	cp .build/release/Mirage $(BUNDLE)/Contents/MacOS/Mirage
	cp Support/Info.plist $(BUNDLE)/Contents/Info.plist
	cp LICENSE Support/StableBar-LICENSE Support/who-switched Support/mirage Support/icon_map.json Support/NowPlaying/now-playing.pl $(BUNDLE)/Contents/Resources/
	@[ "$(IDENTITY)" != "-" ] || echo "No Apple Development certificate found: signing ad hoc. macOS will ask for the permissions again after each build."
	codesign --force --sign "$(IDENTITY)" $(BUNDLE)/Contents/Frameworks/libNowPlaying.dylib
	codesign --force --sign "$(IDENTITY)" $(BUNDLE)

# Moved, not copied: with two copies on disk, macOS could open the wrong one.
install: bundle stop
	mkdir -p $(HOME)/Applications
	rm -rf "$(TARGET)"
	mv $(BUNDLE) "$(TARGET)"
	@mkdir -p "$(BIN)"
	@for tool in $(TOOLS); do link="$(BIN)/$$tool"; \
		if [ -L "$$link" ] || [ ! -e "$$link" ]; then \
			case "$$(readlink "$$link")" in ""|"$(TARGET)"/*) ln -sfn "$(TARGET)/Contents/Resources/$$tool" "$$link";; esac; fi; done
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
