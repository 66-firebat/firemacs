#!/usr/bin/env bash
# Headless test runner for emacs-raw. No display or TTY needed.
# Loads init.el once, then runs every ERT test in tests/.
# Exit 0 if all pass, non-zero otherwise.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
exec emacs --batch -Q \
  -l ert \
  -l init.el \
  $(for f in tests/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
