#!/usr/bin/env bash
# Headless tests for broot/broot.el. No display or TTY needed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
exec emacs --batch -Q -l ert -l "$HERE/broot-test.el" \
  -f ert-run-tests-batch-and-exit
