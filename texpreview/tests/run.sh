#!/usr/bin/env bash
# Headless ERT runner for the texpreview plugin.
# Needs the utftex binary (pkgs/libtexprintf.nix) and AUCTeX for `texmathp'.
# Fails loudly when either is missing.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"

AUCTEX="$(ls -d "$HOME"/.emacs.d/elpa/auctex-* 2>/dev/null | sort | tail -1)"
if [ -z "${AUCTEX:-}" ] || [ ! -f "$AUCTEX/texmathp.el" ]; then
  echo "texpreview tests: AUCTeX (texmathp) not found under ~/.emacs.d/elpa/auctex-*" >&2
  exit 1
fi

if ! command -v utftex >/dev/null 2>&1 && ! compgen -G '/nix/store/*-libtexprintf-*/bin/utftex' >/dev/null; then
  echo "texpreview tests: utftex not found; build pkgs/libtexprintf.nix or install libtexprintf" >&2
  exit 1
fi

exec emacs --batch -Q -L "$ROOT/texpreview" -L "$AUCTEX" -l ert \
  -l "$ROOT/texpreview/texpreview.el" \
  $(for f in "$HERE"/*-test.el; do printf -- '-l %s ' "$f"; done) \
  -f ert-run-tests-batch-and-exit
