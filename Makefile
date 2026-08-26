# Not named NVIM: Neovim exports $NVIM inside :terminal, pointing at its socket
NVIM_BIN ?= nvim
DEPS_DIR ?= .deps
PLENARY_DIR := $(DEPS_DIR)/plenary.nvim
MINIMAL_INIT := tests/minimal_init.lua

.PHONY: all test deps lint format format-check clean

all: format-check lint test

deps: $(PLENARY_DIR)

$(PLENARY_DIR):
	git clone --depth 1 https://github.com/nvim-lua/plenary.nvim $(PLENARY_DIR)

test: deps
	$(NVIM_BIN) --headless --noplugin -u $(MINIMAL_INIT) \
		-c "PlenaryBustedDirectory tests/ { minimal_init = '$(MINIMAL_INIT)' }"

lint:
	luacheck lua tests

format:
	stylua lua tests

format-check:
	stylua --check lua tests

clean:
	rm -rf $(DEPS_DIR)
