.PHONY: help check test bundle dhruva dhruva-fixes
.DEFAULT_GOAL := help

# Read here, before any include, so it names this file even when MAKEFILES loads others.
THIS_MAKEFILE := $(lastword $(MAKEFILE_LIST))
SHELL_FILES := $(wildcard *.sh common/*.sh desktop/*.sh server/*.sh tests/*.sh) common/bundle desktop/dhruva-fixes desktop/dhruva-settings tests/run

# The installer's status tag, coloured only on a terminal and never with NO_COLOR set.
ifeq ($(NO_COLOR)$(if $(MAKE_TERMOUT),,plain),)
esc := $(shell printf '\033')
ok := $(esc)[90m[$(esc)[38;5;154m  OK  $(esc)[90m]$(esc)[0m
else
ok := [  OK  ]
endif

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf " %-12s %s\n", $$1, $$2}' $(THIS_MAKEFILE)

check: ## Lint the shell scripts and workflows (shellcheck, shfmt, actionlint)
	@shellcheck -- $(SHELL_FILES)
	@echo ' $(ok) shellcheck: $(words $(SHELL_FILES)) files'
	@shfmt -d -- $(SHELL_FILES)
	@echo ' $(ok) shfmt: $(words $(SHELL_FILES)) files'
	@actionlint
	@echo ' $(ok) actionlint: $(words $(wildcard .github/workflows/*.yml)) workflows'

test: ## Run every test
	@bash tests/run

bundle: ## Build a release's single-file installer, dist/install.sh
	@mkdir -p dist
	@bash common/bundle >dist/install.sh
	@echo ' $(ok) dist/install.sh: $(words $(wildcard common/*.sh desktop/*.sh server/*.sh)) files inside'

dhruva: ## Write Dhruva's exported settings, desktop/dhruva_config.json, into the desktop script
	@bash desktop/dhruva-settings
	@echo ' $(ok) desktop/install-desktop.sh: Dhruva settings as in desktop/dhruva_config.json'

dhruva-fixes: ## Check the desktop script's fixes to Dhruva against its release and pull requests
	@bash desktop/dhruva-fixes
	@echo ' $(ok) desktop/install-desktop.sh: every fix to Dhruva is still to keep'
