#!/usr/bin/env bash
# The lock is a link to a file outside the repository that holds a valid lock.
set -euo pipefail
mv src/styles/mif-brand.css.lock ../outside-brand.lock
ln -s ../../../outside-brand.lock src/styles/mif-brand.css.lock
