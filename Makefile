BUILD_CONFIGURATION      ?= Debug
MACOSX_DEPLOYMENT_TARGET ?= 14.0

ifdef WHICHSPACE_CODE_SIGN_IDENTITY
SIGNING_FLAGS := WHICHSPACE_CODE_SIGN_IDENTITY='$(WHICHSPACE_CODE_SIGN_IDENTITY)'
endif

ifdef RELEASE
BUILD_CONFIGURATION := Release
endif

# Xcode crashes compiling AppIcon.icon on macOS 15 and older, so builds there
# use the PNGs in the asset catalog
ifeq ($(shell [ "$$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)" -lt 26 ] 2>/dev/null && echo yes),yes)
ICON_FLAGS := EXCLUDED_SOURCE_FILE_NAMES=AppIcon.icon
endif

# Dedicated DerivedData so rebuilding via `make build`/`make test` never
# rewrites the bundle the running app was launched from
RUN_DERIVED_DATA := build/run
RUN_APP          := $(RUN_DERIVED_DATA)/Build/Products/Debug/WhichSpace.app

# Dev version stamp from git describe, e.g. 1.2.0-18-g6d9e2c7-dirty
RUN_VERSION ?= $(patsubst v%,%,$(shell git describe --tags --dirty --match 'v[0-9]*' 2>/dev/null || echo v0.0.0-dev))

SHFMT := shfmt -ci -i 2

.PHONY: all
all: clean fmt lint test

.PHONY: build
build:
	@xcodebuild build \
		-project WhichSpace.xcodeproj \
		-scheme WhichSpace \
		-configuration $(BUILD_CONFIGURATION) \
		-destination 'platform=macOS' \
		$(SIGNING_FLAGS) \
		$(ICON_FLAGS) \
		MACOSX_DEPLOYMENT_TARGET=$(MACOSX_DEPLOYMENT_TARGET)

.PHONY: check
check:
	@$(SHFMT) -d scripts
	@swiftformat --lint .

.PHONY: clean
clean:
	@xcodebuild clean \
		-project WhichSpace.xcodeproj \
		-scheme WhichSpace \
		-configuration $(BUILD_CONFIGURATION) \
		-destination 'platform=macOS'

.PHONY: fix
fix: fmt
	@swiftlint --fix .

.PHONY: fmt
fmt:
	@clover format
	@rumdl fmt --quiet
	@$(SHFMT) -w scripts
	@swiftformat .

.PHONY: lint
lint: lint-scripts
	@swiftlint lint --strict
	@swiftformat --lint .
	@xmllint --noout --nonet --valid WhichSpace/WhichSpace.sdef

# CI only installs the Swift linters
.PHONY: lint-scripts
lint-scripts:
	@if command -v shellcheck >/dev/null && command -v shfmt >/dev/null; then \
		shellcheck scripts/*.sh && $(SHFMT) -d scripts; \
	else \
		echo 'Skipping scripts (shellcheck and shfmt are not installed)'; \
	fi

.PHONY: run
run:
	@pkill -x WhichSpace || :
	@rm -rf $(RUN_APP)
	@xcodebuild -scheme WhichSpace -configuration Debug -derivedDataPath $(RUN_DERIVED_DATA) build $(SIGNING_FLAGS) $(ICON_FLAGS) MARKETING_VERSION=$(RUN_VERSION)
	@open $(RUN_APP) $(if $(LANGUAGE),--args -AppleLanguages "($(LANGUAGE))")

.PHONY: test
test:
	@xcodebuild test \
		-project WhichSpace.xcodeproj \
		-scheme WhichSpace \
		-destination 'platform=macOS' \
		$(SIGNING_FLAGS) \
		$(ICON_FLAGS) \
		MACOSX_DEPLOYMENT_TARGET=$(MACOSX_DEPLOYMENT_TARGET)

.PHONY: update
update:
	@clover run
	@scripts/vendor-minisearch.sh
	@swift package update

.PHONY: website
website:
	@$(MAKE) --no-print-directory -C Website
