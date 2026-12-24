#!/usr/bin/env bash
# The link is made here, not stored: the site's pages are reached through it,
# as in the sites that keep their pages in another folder.
set -euo pipefail
mkdir -p "$(dirname "site/src/content/docs")"
ln -s "../../../pages" "site/src/content/docs"
