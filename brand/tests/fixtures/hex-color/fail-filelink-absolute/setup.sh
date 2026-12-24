#!/usr/bin/env bash
# A tracked file that is a link to an absolute path outside the repository.
# The file it names exists and holds a color on line 3: a gate that follows
# the link reports line 3; a gate that refuses the link reports line 1.
set -euo pipefail
outside="$(cd .. && pwd)/outside-hex-absolute.md"
printf '%s\n' '# Outside' '' '<span style="color: #34d3e8">outside the repository</span>' >"${outside}"
ln -s "${outside}" src/content/docs/leak.md
