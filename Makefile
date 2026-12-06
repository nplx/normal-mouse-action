APP_NAME := NormalMouseAction
BUNDLE_ID := local.normalmouseaction
BUILD_DIR := build
INSTALL_DIR ?= $(HOME)/Applications
OPEN_AFTER_INSTALL ?= 1
SIGNING_IDENTITY ?= $(or $(strip $(shell cat .signing-identity 2>/dev/null)),-)
export SIGNING_IDENTITY
ARCH ?= $(shell uname -m)
APP_ARCHS := arm64 x86_64
MACOS_MIN_VERSION := 13.0
SWIFTC := xcrun swiftc
SWIFT_FLAGS := -swift-version 5 -parse-as-library
TEST_SWIFT_FLAGS := $(SWIFT_FLAGS) -target $(ARCH)-apple-macosx$(MACOS_MIN_VERSION) \
	-module-cache-path "$(BUILD_DIR)/ModuleCache/$(ARCH)"

BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
EXECUTABLE := $(BUNDLE)/Contents/MacOS/$(APP_NAME)
APP_BINARIES := $(foreach arch,$(APP_ARCHS),$(BUILD_DIR)/bin/$(arch)/$(APP_NAME))
BUNDLE_INFO := $(BUNDLE)/Contents/Info.plist
ICON_FILES := AppIcon.icns StatusMouse@1x.png StatusMouse@2x.png StatusMouse@3x.png \
	StatusMouseDisabled@1x.png StatusMouseDisabled@2x.png StatusMouseDisabled@3x.png
BUNDLE_ICONS := $(addprefix $(BUNDLE)/Contents/Resources/,$(ICON_FILES))
SIGNATURE := $(BUNDLE)/Contents/_CodeSignature/CodeResources
SIGNING_SELECTION := $(BUILD_DIR)/SigningIdentity
SOURCES := $(wildcard Sources/*.swift)
GESTURE_TESTS := $(BUILD_DIR)/GestureTests
MOUSE_EVENT_TESTS := $(BUILD_DIR)/MouseEventTests
GESTURE_TEST_SOURCES := Sources/MouseConfiguration.swift Sources/Gesture.swift Tests/GestureTests.swift
MOUSE_EVENT_TEST_SOURCES := Sources/MouseConfiguration.swift Sources/Gesture.swift Sources/MouseEventFilter.swift \
	Sources/SpaceShortcuts.swift Sources/ScrollProcessor.swift Tests/MouseEventTests.swift

.PHONY: all install open test clean FORCE
.DELETE_ON_ERROR:

all: $(SIGNATURE)

$(EXECUTABLE): $(APP_BINARIES)
	@mkdir -p "$(@D)"
	xcrun lipo -create $(foreach binary,$^,"$(binary)") -output "$@"
	@set -e; for arch in $(APP_ARCHS); do xcrun lipo -verify_arch "$$arch" "$@"; done

$(APP_BINARIES): $(BUILD_DIR)/bin/%/$(APP_NAME): $(SOURCES) Sources Makefile
	@mkdir -p "$(@D)"
	$(SWIFTC) $(SWIFT_FLAGS) -target $*-apple-macosx$(MACOS_MIN_VERSION) \
		-module-cache-path "$(BUILD_DIR)/ModuleCache/$*" -O $(SOURCES) -o "$@"

$(BUNDLE_INFO): Resources/Info.plist
	@mkdir -p "$(@D)"
	cp "$<" "$@"
	plutil -lint "$@"

$(BUNDLE)/Contents/Resources/%: Resources/Icons/%
	@mkdir -p "$(@D)"
	cp "$<" "$@"

$(SIGNING_SELECTION): FORCE
	@mkdir -p "$(@D)"
	@if ! [ -f "$@" ] || [ "$$(cat "$@")" != "$$SIGNING_IDENTITY" ]; then \
		printf '%s\n' "$$SIGNING_IDENTITY" > "$@"; \
	fi

$(SIGNATURE): $(EXECUTABLE) $(BUNDLE_INFO) $(BUNDLE_ICONS) $(SIGNING_SELECTION)
	codesign --force --timestamp=none --sign "$$SIGNING_IDENTITY" "$(BUNDLE)"
	codesign --verify --all-architectures --strict --test-requirement='=identifier "$(BUNDLE_ID)"' "$(BUNDLE)"
	@touch "$@"

install: all
	@set -eu; \
	destination="$(INSTALL_DIR)/$(APP_NAME).app"; \
	staging="$(INSTALL_DIR)/.$(APP_NAME).installing"; \
	previous="$$staging/previous.app"; \
	launch() { \
		if [ "$(OPEN_AFTER_INSTALL)" = 1 ]; then /usr/bin/open -g "$$destination" --args --installed; fi; \
	}; \
	mkdir -p "$(INSTALL_DIR)"; \
	if ! mkdir "$$staging"; then \
		printf '%s\n' "Cannot create the installation staging directory at $$staging." >&2; \
		exit 1; \
	fi; \
	cleanup() { \
		if [ -d "$$previous" ] && [ ! -e "$$destination" ] && [ ! -L "$$destination" ]; then \
			mv "$$previous" "$$destination" || return 1; \
		fi; \
		rm -rf "$$staging"; \
	}; \
	trap cleanup EXIT; \
	trap 'exit 1' HUP INT TERM; \
	if [ -L "$$destination" ]; then \
		printf '%s\n' "The installation path at $$destination is a symbolic link." >&2; \
		exit 1; \
	fi; \
	if [ -e "$$destination" ]; then \
		installed_id=$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$$destination/Contents/Info.plist" 2>/dev/null || true); \
		if [ "$$installed_id" != "$(BUNDLE_ID)" ]; then \
			printf '%s\n' "A different app or file occupies the installation path at $$destination." >&2; \
			exit 1; \
		fi; \
		installed_executable="$$destination/Contents/MacOS/$(APP_NAME)"; \
		if cmp -s "$(EXECUTABLE)" "$$installed_executable" && codesign --verify --strict "$$destination"; then \
			printf '%s\n' "Already installed $$destination"; \
			launch; \
			exit 0; \
		fi; \
	fi; \
	ditto "$(BUNDLE)" "$$staging/$(APP_NAME).app"; \
	codesign --verify --strict "$$staging/$(APP_NAME).app"; \
	if [ -d "$$destination" ]; then \
		running=$$(/usr/sbin/lsof -a -t -d txt "$$installed_executable" 2>/dev/null || true); \
		if [ -n "$$running" ]; then \
			printf '%s\n' "$$running" | /usr/bin/xargs /bin/kill -TERM; \
			for attempt in 1 2 3 4 5 6 7 8 9 10; do \
				if ! /usr/sbin/lsof -a -t -d txt "$$installed_executable" >/dev/null 2>&1; then break; fi; \
				sleep 0.2; \
			done; \
			if /usr/sbin/lsof -a -t -d txt "$$installed_executable" >/dev/null 2>&1; then \
				printf '%s\n' "The installed $(APP_NAME) is still running." >&2; \
				exit 1; \
			fi; \
		fi; \
		mv "$$destination" "$$previous"; \
	fi; \
	mv "$$staging/$(APP_NAME).app" "$$destination"; \
	printf '%s\n' "Installed $$destination"; \
	launch

open:
	/usr/bin/open "$(INSTALL_DIR)/$(APP_NAME).app"

test: $(GESTURE_TESTS) $(MOUSE_EVENT_TESTS)
	"$(GESTURE_TESTS)"
	"$(MOUSE_EVENT_TESTS)"

$(GESTURE_TESTS): $(GESTURE_TEST_SOURCES) Makefile
	@mkdir -p "$(@D)"
	$(SWIFTC) $(TEST_SWIFT_FLAGS) $(GESTURE_TEST_SOURCES) -o "$@"

$(MOUSE_EVENT_TESTS): $(MOUSE_EVENT_TEST_SOURCES) Makefile
	@mkdir -p "$(@D)"
	$(SWIFTC) $(TEST_SWIFT_FLAGS) $(MOUSE_EVENT_TEST_SOURCES) -o "$@"

clean:
	rm -rf "$(BUNDLE)" "$(GESTURE_TESTS)" "$(MOUSE_EVENT_TESTS)" "$(BUILD_DIR)/bin" "$(BUILD_DIR)/ModuleCache" "$(SIGNING_SELECTION)"
