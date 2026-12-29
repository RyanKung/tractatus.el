# SPDX-License-Identifier: GPL-3.0-or-later
# Run from the repository root with make check.
EMACS ?= emacs
LISPM_UI ?= $(HOME)/Agents/lispm-ui
TIMEOUT ?= timeout
RUN = $(TIMEOUT) 45 "$(EMACS)" -Q --batch -L "$(LISPM_UI)" -L . -L test

.PHONY: check test compile checkdoc release
.DEFAULT_GOAL := check
release:
	EMACS="$(EMACS)" LISPM_UI="$(LISPM_UI)" ./macos/build.sh

check: compile checkdoc test

test:
	$(RUN) --eval '(mapc (function load) (directory-files "test" t "-test.el$$"))' -f ert-run-tests-batch-and-exit

# Compile in a fresh directory. Stale bytecode would shadow local sources.
compile:
	@set -eu; tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	mkdir -p "$$tmp/lispm"; cp -R *.el graph.json test "$$tmp/lispm/"; \
	if test -f "$(LISPM_UI)/lispm-package.el"; then cp macos/*.el "$$tmp/lispm/"; fi; \
	ln -s "$(abspath src)" "$$tmp/lispm/src"; cd "$$tmp/lispm"; \
	$(RUN) --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile *.el test/*.el

checkdoc:
	$(RUN) --eval "(require 'checkdoc)" --eval '(dolist (file command-line-args-left) (checkdoc-file file))' *.el test/*.el macos/*.el
