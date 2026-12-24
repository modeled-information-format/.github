#!/usr/bin/env bash
# Links in the content folder whose NAMES are not Diataxis names. A link is
# one tracked entry, not a folder, so docs-folders does not judge its name.
set -euo pipefail
ln -s ../../../docs/tutorials src/content/docs/tutorial
ln -s ../../../docs/adr src/content/docs/decisions
ln -s ../../../lib src/content/docs/pages
