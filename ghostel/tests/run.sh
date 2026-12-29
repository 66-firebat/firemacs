#!/usr/bin/env bash
# Headless ERT runner for ghostfire.  No display or ghostel process needed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE/.."
exec emacs --batch -Q -L "$HERE/../../subscript-names" -l ert \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
