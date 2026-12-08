#!/usr/bin/env bash
# Headless ERT runner for the floatframe plugin. posframe is a soft dependency
# and is not needed here: the tests stub its entry points.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
exec emacs --batch -Q -L "$ROOT/floatframe" -l ert \
  -l "$ROOT/floatframe/floatframe.el" \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
