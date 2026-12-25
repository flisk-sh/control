#!/usr/bin/env bash
# Builds and runs the core tests with swiftc. Exit code 1 when one fails.
set -euo pipefail
cd "$(dirname "$0")/.."
export OUT="${OUT:-build/bin}"
ONLY=tests bash scripts/compile.sh
exec "$OUT/core-tests"
