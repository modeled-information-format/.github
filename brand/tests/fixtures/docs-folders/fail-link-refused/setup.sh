#!/usr/bin/env bash
# Wrong-named links in docs/ whose targets the gate refuses or cannot find.
# The repository has no content link, so no other rule reads these links:
# docs-folders reports each one, with the reason and the name. A link with a
# name that is not wrong is not this rule's to report.
set -euo pipefail
ln -s /somewhere/else/guides docs/guides
ln -s ../../outside/tutorial docs/tutorial
ln -s ../nothing-here docs/concepts
ln -s /somewhere/else/notes docs/notes
