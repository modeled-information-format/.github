#!/usr/bin/env bash
# Build output is made here, not stored: a contributor's global gitignore
# would otherwise drop it from the fixture.
set -euo pipefail
mkdir -p dist site/dist src/dist site/src/node_modules/pkg
for d in dist site/dist src/dist site/src/node_modules/pkg; do
  printf 'a { color: #ff00ff; }\n' >"${d}/built.css"
done
