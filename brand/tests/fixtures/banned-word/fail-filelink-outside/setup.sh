#!/usr/bin/env bash
# docs/leak.md links outside the repository (never opened); docs/draft.md
# links to a tracked file (read, reported under the page's name).
set -euo pipefail
outside="$(cd .. && pwd)/outside-banned.md"
printf '%s\n' '# Outside' '' 'A seamless thing, outside the repository.' >"${outside}"
ln -s "${outside}" docs/leak.md
ln -s ../notes/draft.md docs/draft.md
