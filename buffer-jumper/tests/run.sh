#!/usr/bin/env bash
# Headless ERT runner for the buffer-jumper plugin.  No display or TTY needed.
# Loads only this plugin (and the test files), not the whole config.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PLUGIN="$(cd "$HERE/.." && pwd)"
cd "$PLUGIN"
exec emacs --batch -Q \
  -l ert \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
