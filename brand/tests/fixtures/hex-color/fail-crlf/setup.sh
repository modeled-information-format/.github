#!/usr/bin/env bash
# A page with CRLF line endings, written here so that no git setting can
# change them.
set -euo pipefail
mkdir -p src/content/docs
# shellcheck disable=SC2016 # the backticks below are Markdown, not a command
printf '%s\r\n' '# CRLF' '' '```css' '.a { color: #000000; }' '```' '' \
  '<b style="color: #ff0000">after the fence</b>' '' \
  'A span, `#34d3e8`, is data.' >src/content/docs/crlf.md
