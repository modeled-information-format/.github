#!/usr/bin/env bash
# Two links that leave the repository: one climbs out of it, one is absolute.
# Neither target is opened by the gate, and neither needs to exist.
set -euo pipefail
mkdir -p src/content site/src/content
ln -s ../../../outside-the-repository src/content/docs
ln -s /nonexistent/style-gate-fixture site/src/content/docs
