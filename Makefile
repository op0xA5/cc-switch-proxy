CC_SWITCH_REPO ?= https://github.com/farion1231/cc-switch.git
CC_SWITCH_VERSION ?= v3.16.1
CC_SWITCH_DIR ?= cc-switch
PATCH_DIR ?= patches
TARGET ?= release
PROXY_VERSION ?= 0.1.0
DIST_DIR ?= dist
HOST_TARGET := $(shell rustc -vV 2>/dev/null | awk '/^host:/ {print $$2}')
TARGET_TRIPLE ?= $(HOST_TARGET)
RELEASE_TARGETS ?= $(HOST_TARGET)
RELEASE_TAG ?= cc-switch-proxy-v$(PROXY_VERSION)-cc-switch-$(patsubst v%,%,$(CC_SWITCH_VERSION))
RELEASE_TITLE ?= cc-switch-proxy $(PROXY_VERSION) ($(CC_SWITCH_VERSION))
RELEASE_NOTES_FILE ?=
GH_REPO ?=
CARGO_PROFILE_FLAG := $(if $(filter release,$(TARGET)),--release,)
TARGET_EXE_SUFFIX := $(if $(findstring windows,$(TARGET_TRIPLE)),.exe,)

CARGO_MANIFEST := $(CC_SWITCH_DIR)/src-tauri/Cargo.toml
CC_SWITCH_PROXY_BIN := $(CC_SWITCH_DIR)/src-tauri/target/$(TARGET)/cc-switch-proxy
CC_SWITCH_PROXY_TARGET_BIN := $(CC_SWITCH_DIR)/src-tauri/target/$(TARGET_TRIPLE)/$(TARGET)/cc-switch-proxy$(TARGET_EXE_SUFFIX)
PROVIDER_CATALOG := $(CC_SWITCH_DIR)/src-tauri/src/bin/cc-switch-proxy-provider-catalog.json
PATCH_STAMP_DIR := $(CC_SWITCH_DIR)/.cc-switch-proxy-patches

.PHONY: all source patch catalog build build-target build-all package-target package-all dist-all github-release release-clean clean distclean print-version print-release-config

all: build

print-version:
	@echo $(CC_SWITCH_VERSION)

print-release-config:
	@echo "CC_SWITCH_VERSION=$(CC_SWITCH_VERSION)"
	@echo "PROXY_VERSION=$(PROXY_VERSION)"
	@echo "HOST_TARGET=$(HOST_TARGET)"
	@echo "TARGET_TRIPLE=$(TARGET_TRIPLE)"
	@echo "RELEASE_TARGETS=$(RELEASE_TARGETS)"
	@echo "RELEASE_TAG=$(RELEASE_TAG)"
	@echo "DIST_DIR=$(DIST_DIR)"

source:
	@if [ ! -d "$(CC_SWITCH_DIR)/.git" ]; then \
		echo "Cloning cc-switch $(CC_SWITCH_VERSION) into $(CC_SWITCH_DIR)"; \
		git clone --branch "$(CC_SWITCH_VERSION)" --depth 1 "$(CC_SWITCH_REPO)" "$(CC_SWITCH_DIR)"; \
	else \
		echo "Using existing $(CC_SWITCH_DIR) checkout"; \
	fi
	@git -C "$(CC_SWITCH_DIR)" rev-parse --verify HEAD >/dev/null

patch: source
	@set -e; \
	mkdir -p "$(PATCH_STAMP_DIR)"; \
	for patch in $(PATCH_DIR)/*.patch; do \
		stamp="$(PATCH_STAMP_DIR)/$$(basename "$$patch").applied"; \
		if [ -f "$$stamp" ]; then \
			echo "Patch already applied: $$patch"; \
		else \
			echo "Applying $$patch"; \
			git -C "$(CC_SWITCH_DIR)" apply "../$$patch"; \
			touch "$$stamp"; \
		fi; \
	done

catalog: patch
	@node scripts/extract-codex-provider-catalog.mjs \
		"$(CC_SWITCH_DIR)/src/config/codexProviderPresets.ts" \
		"$(PROVIDER_CATALOG)"

build: catalog
	@echo "Building cc-switch-proxy"
	@CC_SWITCH_PROXY_BUILD_TIME="$$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
	CC_SWITCH_PROXY_GIT_COMMIT="$$(git -C "$(CC_SWITCH_DIR)" rev-parse --short HEAD)" \
	cargo build --manifest-path "$(CARGO_MANIFEST)" --bin cc-switch-proxy $(CARGO_PROFILE_FLAG)
	@echo "$(CC_SWITCH_PROXY_BIN)"

build-target: catalog
	@if [ -z "$(TARGET_TRIPLE)" ]; then \
		echo "TARGET_TRIPLE is empty; install Rust or pass TARGET_TRIPLE=<triple>" >&2; \
		exit 2; \
	fi
	@if command -v rustup >/dev/null 2>&1; then \
		if ! rustup target list --installed | grep -qx "$(TARGET_TRIPLE)"; then \
			echo "Rust target $(TARGET_TRIPLE) is not installed." >&2; \
			echo "Run: rustup target add $(TARGET_TRIPLE)" >&2; \
			exit 2; \
		fi; \
	elif [ "$(TARGET_TRIPLE)" != "$(HOST_TARGET)" ]; then \
		echo "rustup is not installed, and TARGET_TRIPLE=$(TARGET_TRIPLE) is not the host target $(HOST_TARGET)." >&2; \
		echo "Install rustup or build this target on a native runner." >&2; \
		exit 2; \
	fi
	@echo "Building cc-switch-proxy for $(TARGET_TRIPLE)"
	@CC_SWITCH_PROXY_BUILD_TIME="$$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
	CC_SWITCH_PROXY_GIT_COMMIT="$$(git -C "$(CC_SWITCH_DIR)" rev-parse --short HEAD)" \
	cargo build --manifest-path "$(CARGO_MANIFEST)" --bin cc-switch-proxy --target "$(TARGET_TRIPLE)" $(CARGO_PROFILE_FLAG)
	@echo "$(CC_SWITCH_PROXY_TARGET_BIN)"

build-all: catalog
	@set -e; \
	for target in $(RELEASE_TARGETS); do \
		$(MAKE) build-target TARGET_TRIPLE="$$target"; \
	done

package-target: build-target
	@scripts/package-target.sh \
		"$(CC_SWITCH_PROXY_TARGET_BIN)" \
		"$(TARGET_TRIPLE)" \
		"$(PROXY_VERSION)" \
		"$(CC_SWITCH_VERSION)" \
		"$(DIST_DIR)"

package-all dist-all: catalog
	@set -e; \
	for target in $(RELEASE_TARGETS); do \
		$(MAKE) package-target TARGET_TRIPLE="$$target"; \
	done

github-release: dist-all
	@scripts/github-release.sh \
		"$(RELEASE_TAG)" \
		"$(DIST_DIR)" \
		"$(RELEASE_TITLE)" \
		"$(RELEASE_NOTES_FILE)" \
		"$(GH_REPO)"

release-clean:
	rm -rf "$(DIST_DIR)"

clean:
	@if [ -f "$(CARGO_MANIFEST)" ]; then \
		cargo clean --manifest-path "$(CARGO_MANIFEST)"; \
	fi

distclean:
	rm -rf "$(CC_SWITCH_DIR)"
