#!/usr/bin/env bash
# The site's pages are in a folder under docs/, reached through a link.
set -euo pipefail
mkdir -p src/content
ln -s ../../docs/site src/content/docs
