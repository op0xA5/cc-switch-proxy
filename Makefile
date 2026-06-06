CC_SWITCH_REPO ?= https://github.com/farion1231/cc-switch.git
CC_SWITCH_VERSION ?= v3.16.1
CC_SWITCH_DIR ?= cc-switch
PATCH_DIR ?= patches
TARGET ?= release

CARGO_MANIFEST := $(CC_SWITCH_DIR)/src-tauri/Cargo.toml
CC_SWITCH_PROXY_BIN := $(CC_SWITCH_DIR)/src-tauri/target/$(TARGET)/cc-switch-proxy

.PHONY: all source patch build clean distclean print-version

all: build

print-version:
	@echo $(CC_SWITCH_VERSION)

source:
	@if [ ! -d "$(CC_SWITCH_DIR)/.git" ]; then \
		echo "Cloning cc-switch $(CC_SWITCH_VERSION) into $(CC_SWITCH_DIR)"; \
		git clone --branch "$(CC_SWITCH_VERSION)" --depth 1 "$(CC_SWITCH_REPO)" "$(CC_SWITCH_DIR)"; \
	else \
		echo "Using existing $(CC_SWITCH_DIR) checkout"; \
	fi
	@git -C "$(CC_SWITCH_DIR)" rev-parse --verify HEAD >/dev/null

patch: source
	@if [ -f "$(CC_SWITCH_DIR)/.cc-switch-proxy-patched" ]; then \
		echo "Patches already applied"; \
	else \
		set -e; \
		for patch in $(PATCH_DIR)/*.patch; do \
			echo "Applying $$patch"; \
			git -C "$(CC_SWITCH_DIR)" apply "../$$patch"; \
		done; \
		touch "$(CC_SWITCH_DIR)/.cc-switch-proxy-patched"; \
	fi

build: patch
	@echo "Building cc-switch-proxy"
	@CC_SWITCH_PROXY_BUILD_TIME="$$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
	CC_SWITCH_PROXY_GIT_COMMIT="$$(git -C "$(CC_SWITCH_DIR)" rev-parse --short HEAD)" \
	cargo build --manifest-path "$(CARGO_MANIFEST)" --bin cc-switch-proxy --$(TARGET)
	@echo "$(CC_SWITCH_PROXY_BIN)"

clean:
	@if [ -f "$(CARGO_MANIFEST)" ]; then \
		cargo clean --manifest-path "$(CARGO_MANIFEST)"; \
	fi

distclean:
	rm -rf "$(CC_SWITCH_DIR)"
