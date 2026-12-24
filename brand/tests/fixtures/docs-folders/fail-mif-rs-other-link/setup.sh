#!/usr/bin/env bash
# In mif-rs the exception covers one link: site/src/content/docs/references
# leading to docs/references. Not the same name at that path leading
# elsewhere, not the same name in another content folder, and no other name.
set -euo pipefail
ln -s ../../../../lib/refs site/src/content/docs/references
ln -s ../../../docs/references src/content/docs/references
ln -s ../../../../docs/reference site/src/content/docs/guides
