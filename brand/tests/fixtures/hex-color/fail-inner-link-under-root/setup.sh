#!/usr/bin/env bash
# The content folder is itself a link to docs/, and docs/ holds a folder link.
set -euo pipefail
mkdir -p src/content
ln -s ../../docs src/content/docs
ln -s ../extra docs/more
