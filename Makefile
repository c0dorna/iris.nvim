# Not named NVIM: Neovim exports $NVIM inside :terminal, pointing at its socket
NVIM_BIN ?= nvim
DEPS_DIR ?= .deps
PLENARY_DIR := $(DEPS_DIR)/plenary.nvim
MINIMAL_INIT := tests/minimal_init.lua
REPORT := $(DEPS_DIR)/test-report.txt
SOURCES := lua plugin tests

# pipefail, so piping the runner through tee cannot hide a non-zero exit
SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

.PHONY: all test deps lint format format-check clean

all: format-check lint test

deps: $(PLENARY_DIR)

$(PLENARY_DIR):
	git clone --depth 1 https://github.com/nvim-lua/plenary.nvim $(PLENARY_DIR)

test: deps
	@$(NVIM_BIN) --headless --noplugin -u $(MINIMAL_INIT) \
		-c "PlenaryBustedDirectory tests/ { minimal_init = '$(MINIMAL_INIT)', sequential = true }" | tee $(REPORT)
	@# A spec file whose child crashed never reports, and the runner still exits
	@# zero for it, so a run that looks green can be hiding a file that never ran.
	@found=$$(grep -c '^Testing:' $(REPORT)); \
	expected=$$(find tests -name '*_spec.lua' | wc -l); \
	if [ "$$found" -ne "$$expected" ]; then \
		echo "iris: only $$found of $$expected spec files reported, see $(REPORT)"; \
		exit 1; \
	fi; \
	echo "iris: all $$expected spec files reported"

lint:
	luacheck $(SOURCES)

format:
	stylua $(SOURCES)

format-check:
	stylua --check $(SOURCES)

clean:
	rm -rf $(DEPS_DIR)
