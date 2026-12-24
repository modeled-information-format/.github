#!/usr/bin/env bash
# The site's copy and lock are links to the tracked copy and lock in src/.
set -euo pipefail
mkdir -p site/src/styles
ln -s ../../../src/styles/mif-brand.css site/src/styles/mif-brand.css
ln -s ../../../src/styles/mif-brand.css.lock site/src/styles/mif-brand.css.lock
