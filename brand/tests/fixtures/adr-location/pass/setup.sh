#!/usr/bin/env bash
# Build output is made here, not stored (see hex-color/pass/setup.sh).
set -euo pipefail
mkdir -p dist/adr node_modules/pkg/docs/decisions
printf '# Built copy\n' >dist/adr/0001-built.md
printf '# Vendored\n' >node_modules/pkg/docs/decisions/0001-vendored.md
