#!/usr/bin/env bash
# The same kind of link inside a site's content folder. There the refusal is
# already reported once, as a link error: the name is not reported a second
# time on the same line.
set -euo pipefail
ln -s /somewhere/else/guides src/content/docs/guides
