#!/usr/bin/env bash
# Links in the content folder whose NAMES are right, or are no Diataxis name
# at all. A link's name is the URL segment the site publishes, so docs-folders
# judges it as it judges a folder's. A link that leads to one file is not a
# folder, whatever its name.
set -euo pipefail
ln -s ../../../docs/tutorials src/content/docs/tutorials
ln -s ../../../docs/adr src/content/docs/adr
ln -s ../../../lib src/content/docs/pages
ln -s ../../../lib/guides/page.md src/content/docs/concepts
