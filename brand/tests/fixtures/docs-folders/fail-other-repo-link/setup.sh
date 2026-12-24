#!/usr/bin/env bash
# mif-rs publishes docs/references/ through this link: the address of its
# RFC 9457 problem types. Exempt in that repository only.
set -euo pipefail
ln -s ../../../../docs/references site/src/content/docs/references
