#!/usr/bin/env bash
# Headless ERT runner for the buffer-jumper plugin.  No display or TTY needed.
# Puts the vai plugin on the load path (buffer-jumper depends on it) and the
# installed consult package, since the picker uses consult for its front end and
# preview.  Fails loudly if consult is not installed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PLUGIN="$(cd "$HERE/.." && pwd)"
VAI="$(cd "$PLUGIN/../vai" && pwd)"

CONSULT="$(ls -d "$HOME"/.emacs.d/elpa/consult-* 2>/dev/null | sort | tail -1)"
if [ -z "${CONSULT:-}" ] || [ ! -f "$CONSULT/consult.el" ]; then
  echo "buffer-jumper tests: consult package not found under ~/.emacs.d/elpa/consult-*" >&2
  exit 1
fi

cd "$PLUGIN"
exec emacs --batch -Q \
  -L "$VAI" -L "$PLUGIN" -L "$CONSULT" \
  -l ert \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
