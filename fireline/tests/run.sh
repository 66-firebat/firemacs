#!/usr/bin/env bash
# Headless tests for fireline.el. No display or TTY needed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
exec emacs --batch -Q -l ert -l "$HERE/fireline-test.el" \
  -f ert-run-tests-batch-and-exit
