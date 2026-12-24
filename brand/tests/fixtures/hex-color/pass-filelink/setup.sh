#!/usr/bin/env bash
# A tracked file that is a link to another tracked file of the repository.
set -euo pipefail
ln -s ../../../docs/deployment.md src/content/docs/deployment.md
