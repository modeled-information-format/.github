#!/usr/bin/env bash
# A page that is a link to a tracked file elsewhere in the repository: the
# page is published, so its text is read, and the finding names the page.
set -euo pipefail
ln -s ../../../notes/palette.md src/content/docs/palette.md
