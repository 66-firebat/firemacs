#!/usr/bin/env bash
# Headless ERT runner for the statuscolumn plugin.  Loads vai (the label glyph
# source) and statuscolumn.el, then its tests.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
exec emacs --batch -Q -L "$ROOT/vai" -L "$HERE/.." -l ert \
  -l "$ROOT/vai/vai.el" \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
