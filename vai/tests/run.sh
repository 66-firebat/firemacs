#!/usr/bin/env bash
# Headless ERT runner for the vai plugin.  Loads only vai.el and its tests.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE/.."
exec emacs --batch -Q -l ert \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
