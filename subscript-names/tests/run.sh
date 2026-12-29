#!/usr/bin/env bash
# Headless ERT runner for the subscript-names plugin.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
exec emacs --batch -Q -L "$HERE/.." -l ert \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
