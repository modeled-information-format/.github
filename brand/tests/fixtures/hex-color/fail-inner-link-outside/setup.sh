#!/usr/bin/env bash
# Folder links inside the content folder that are refused: two leave the
# repository (the folder outside exists and holds a color), two form a loop,
# one leads to nothing that is tracked.
set -euo pipefail
mkdir -p ../outside-inner
printf '%s\n' '# Outside' '' '<span style="color: #34d3e8">outside</span>' >../outside-inner/page.md
cd src/content/docs
ln -s "$(cd ../../../../outside-inner && pwd)" out-abs
ln -s ../../../../outside-inner out-rel
ln -s loop-b loop-a
ln -s loop-a loop-b
ln -s ../../../missing-folder gone
