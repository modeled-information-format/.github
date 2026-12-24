#!/usr/bin/env bash
# The site lives in web/, and its pages are reached through a link inside it.
set -euo pipefail
mkdir -p web/src/content
ln -s ../../docs web/src/content/docs
