#!/usr/bin/env bash
# Chains of links. a -> b -> a tracked file: both pages are read. c -> d -> a
# file outside the repository: neither is opened. e -> f -> e: a loop.
# g -> a tracked folder link -> notes/: followed, and read.
set -euo pipefail
cd src/content/docs
ln -s b.md a.md
ln -s ../../../notes/palette.md b.md
printf '%s\n' '# Outside' '' '<span style="color: #34d3e8">outside the repository</span>' >../../../../outside-hex-chain.md
ln -s d.md c.md
ln -s ../../../../outside-hex-chain.md d.md
ln -s f.md e.md
ln -s e.md f.md
ln -s ../../../notes shelf
ln -s shelf/palette.md g.md
