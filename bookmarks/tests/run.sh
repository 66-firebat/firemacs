#!/usr/bin/env bash
# Headless ERT runner for the bookmarks plugin.
# Loads bookmarks.el by its real path, then its tests.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
exec emacs --batch -Q -l ert \
  -l "$ROOT/bookmarks/bookmarks.el" \
  -l "$HERE/bookmarks-test.el" \
  -f ert-run-tests-batch-and-exit
