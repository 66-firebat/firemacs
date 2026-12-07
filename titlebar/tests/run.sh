#!/usr/bin/env bash
# Headless ERT runner for the titlebar plugin.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
exec emacs --batch -Q -L "$HERE/.." -l ert \
  -l "$ROOT/titlebar/titlebar.el" \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
