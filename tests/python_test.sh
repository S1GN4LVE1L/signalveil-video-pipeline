#!/usr/bin/env bash
# Runs the tests written in Python: they put canned pages in place of fetch(), so they need no network.
set -euo pipefail
for f in "$(dirname "$0")"/*_test.py; do python3 -B "$f"; done
