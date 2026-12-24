#!/usr/bin/env bash
# One link names a folder with no tracked file; the other reaches its pages
# through a second link.
set -euo pipefail
mkdir -p src/content site/src/content
ln -s ../../no-such-folder src/content/docs
ln -s pages alias
ln -s ../../../alias site/src/content/docs
