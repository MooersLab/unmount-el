# Makefile for unmount.el
#
# Targets:
#   make          Byte-compile, run checkdoc, and run the tests.
#   make compile  Byte-compile with warnings treated as errors.
#   make test     Run the ERT test suite in batch mode.
#   make checkdoc Check the documentation strings.
#   make lint     Run package-lint (downloads it from MELPA once).
#   make clean    Remove compiled files and the local package cache.

EMACS ?= emacs
BATCH = $(EMACS) -Q --batch -L . -L test
ELPA_DIR = .elpa

SRCS = unmount.el
TESTS = test/unmount-test.el

.PHONY: all compile test checkdoc lint clean

all: compile checkdoc test

compile:
	$(BATCH) --eval "(setq byte-compile-error-on-warn t)" \
	  -f batch-byte-compile $(SRCS)

test:
	$(BATCH) -l ert -l $(TESTS) -f ert-run-tests-batch-and-exit

checkdoc:
	$(BATCH) --eval "(checkdoc-file \"unmount.el\")" 2>&1 | tee checkdoc.log
	@! grep -q "unmount.el:" checkdoc.log
	@rm -f checkdoc.log

lint:
	$(BATCH) --eval "(progn \
	  (setq package-user-dir (expand-file-name \"$(ELPA_DIR)\")) \
	  (require 'package) \
	  (add-to-list 'package-archives '(\"melpa\" . \"https://melpa.org/packages/\") t) \
	  (package-initialize) \
	  (unless (package-installed-p 'package-lint) \
	    (package-refresh-contents) \
	    (package-install 'package-lint)) \
	  (require 'package-lint))" \
	  -f package-lint-batch-and-exit $(SRCS)

clean:
	rm -f *.elc test/*.elc checkdoc.log
	rm -rf $(ELPA_DIR)
