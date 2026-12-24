#!/usr/bin/env bash
# Links in the content folder, and one in docs/, whose NAMES are wrong. Each
# leads to a folder with a right name: the site would still publish the pages
# under the link's name.
set -euo pipefail
ln -s ../../../docs/tutorials src/content/docs/tutorial
ln -s ../../../docs/how-to src/content/docs/guides
ln -s ../../../docs/reference src/content/docs/references
ln -s ../../../docs/explanation src/content/docs/concepts
ln -s ../../../docs/adr src/content/docs/decisions
ln -s ../../../lib src/content/docs/library
ln -s ../lib/pages docs/howto
