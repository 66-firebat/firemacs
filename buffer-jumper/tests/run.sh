#!/usr/bin/env bash
# Headless ERT runner for the buffer-jumper plugin.  No display or TTY needed.
# Puts the vai plugin on the load path (buffer-jumper depends on it).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PLUGIN="$(cd "$HERE/.." && pwd)"
VAI="$(cd "$PLUGIN/../vai" && pwd)"
cd "$PLUGIN"
exec emacs --batch -Q \
  -L "$VAI" -L "$PLUGIN" \
  -l ert \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
