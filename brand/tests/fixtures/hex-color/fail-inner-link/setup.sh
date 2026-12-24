#!/usr/bin/env bash
# Folder links inside the content folder:
#   adr      -> records/adr        a link directly in the content folder
#   records  -> records            a second route to records/adr
#   guides/deep/more -> shelf      a link three folders down
#   shelf/inner -> library         a link inside a linked folder
set -euo pipefail
ln -s ../../../../records/adr site/src/content/docs/adr
ln -s ../../../../records site/src/content/docs/records
ln -s ../../../../../../shelf site/src/content/docs/guides/deep/more
ln -s ../library shelf/inner
