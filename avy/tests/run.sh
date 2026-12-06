#!/usr/bin/env bash
# Run the avy binding tests in batch.  Exit non-zero on any failure.
cd "$(dirname "$0")" && emacs --batch -Q -l ert -l avy-test.el -f ert-run-tests-batch-and-exit
