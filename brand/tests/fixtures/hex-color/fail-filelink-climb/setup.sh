#!/usr/bin/env bash
# A tracked file that is a relative link climbing out of the repository.
set -euo pipefail
printf '%s\n' '# Outside' '' '<span style="color: #34d3e8">outside the repository</span>' >../outside-hex-climb.md
ln -s ../../../../outside-hex-climb.md src/content/docs/leak.md
