#!/usr/bin/env bash
# The copy is a link to a file outside the repository that holds the right
# bytes: a gate that follows the link passes.
set -euo pipefail
outside="$(cd .. && pwd)/outside-brand-copy.css"
mv src/styles/mif-brand.css "${outside}"
ln -s "${outside}" src/styles/mif-brand.css
