#!/usr/bin/env bash
# Tests for the shell script inside .github/workflows/pin-check.yml.
#
# As in workflow-tests.sh, the script is not copied here: the `run: |` block of
# the step is cut out of the workflow file and run as written, with SCAN_DIR
# set to a folder of invented workflow files made by this test.
#
# What is tested: a reference on the `uses:` line, and a reference on the line
# after `uses: >-`, `uses: >`, `uses: |` or a bare `uses:`, are judged the same
# way. A full 40-character commit SHA passes; a tag, a branch, a short SHA or
# no ref fails; `./` and `docker://...@sha256:` are exempt in both forms. Then
# the other spellings the workflow's header lists, the forms it fails closed,
# what it reads in a file that is not YAML, and a scan folder that is missing
# or empty.
#
# Usage: bash brand/tests/pin-check-tests.sh   (also run by run.sh)

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
workflow="${PIN_CHECK_WORKFLOW:-${here}/../../.github/workflows/pin-check.yml}"

work="$(mktemp -d "${TMPDIR:-/tmp}/pin-check-tests.XXXXXX")"
trap 'rm -rf "${work}"' EXIT

passed=0
failed=0

ok() {
  passed=$((passed + 1))
  echo "ok    $1"
}

not_ok() {
  failed=$((failed + 1))
  echo "FAIL  $1"
  shift
  local line
  for line in "$@"; do
    echo "        ${line}"
  done
}

# run_block <step name>: print the `run: |` script of the step with that name.
run_block() {
  awk -v name="$1" '
    /^[ ]*- name: / { inrun = 0; hit = (index($0, "- name: " name) > 0) }
    hit && /^[ ]*run: \|[ \t]*$/ { match($0, /^[ ]*/); indent = RLENGTH + 2; inrun = 1; next }
    inrun {
      if ($0 ~ /^[ \t]*$/) { print ""; next }
      match($0, /^[ ]*/)
      if (RLENGTH < indent) { inrun = 0; hit = 0; next }
      print substr($0, indent + 1)
    }' "${workflow}"
}

run_block "Assert every \`uses:\` is pinned" >"${work}/pin-check.sh"
if [ -s "${work}/pin-check.sh" ]; then
  ok "the pin-check script is found in the workflow"
else
  not_ok "the pin-check script is found in the workflow" "no run block cut from ${workflow}"
fi

sha="0123456789abcdef0123456789abcdef01234567"

# pin_check <tree>: run the script in the tree with SCAN_DIR=.github; the exit
# code goes to `code`, the output to ${work}/out, and the reported findings, as
# `<file> <line> <value>`, sorted, to ${work}/got.
pin_check() {
  code=0
  (cd "$1" && env SCAN_DIR=.github bash "${work}/pin-check.sh") >"${work}/out" 2>&1 || code=$?
  sed -n 's/^::error file=\([^,]*\),line=\([0-9]*\)::[^:]*: *\(.*\)$/\1 \2 \3/p' "${work}/out" |
    LC_ALL=C sort >"${work}/got"
}

# expect <label> <exit code> <expected findings, one `<file> <line> <value>`
# per line, or ''>
expect() {
  printf '%s' "$3" | sed '/^$/d' | LC_ALL=C sort >"${work}/want"
  if [ "${code}" -ne "$2" ]; then
    not_ok "$1" "exit code ${code}, expected $2" "$(cat "${work}/out")"
  elif ! diff "${work}/want" "${work}/got" >"${work}/diff" 2>&1; then
    not_ok "$1" "findings (< expected, > reported):" "$(cat "${work}/diff")" "$(cat "${work}/out")"
  else
    ok "$1"
  fi
}

tree() {
  rm -rf "${work:?}/$1"
  mkdir -p "${work}/$1/.github/workflows"
  printf '%s' "${work}/$1"
}

# ---- references on the `uses:` line (the behavior before folded forms) --------

t="$(tree inline-pass)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  a:
    uses: example-org/.github/.github/workflows/reusable.yml@${sha}
  b:
    uses: ./.github/workflows/local.yml
  c:
    steps:
      - uses: actions/checkout@${sha} # v7.0.1
      - name: container
        uses: docker://alpine@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
EOF
pin_check "${t}"
expect "inline: a full SHA, a local path and a digest-pinned container pass" 0 ""

t="$(tree inline-fail)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  a:
    uses: example-org/.github/.github/workflows/reusable.yml@main
  c:
    steps:
      - uses: actions/checkout@v7 # ${sha}
      - uses: actions/setup-node@0123456
      - uses: actions/cache@${sha}
EOF
pin_check "${t}"
expect "inline: a branch, a tag and a short SHA fail; a comment cannot pass one" 1 \
  ".github/workflows/a.yml 3 example-org/.github/.github/workflows/reusable.yml@main
.github/workflows/a.yml 6 actions/checkout@v7
.github/workflows/a.yml 7 actions/setup-node@0123456
"

# ---- references on the line after `uses:` ------------------------------------

t="$(tree folded-pass)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  a:
    uses: >-
      example-org/.github/.github/workflows/reusable.yml@${sha}
  b:
    uses: >-
      ./.github/workflows/local.yml
  c:
    steps:
      - uses: >-
          actions/checkout@${sha}
        with:
          persist-credentials: false
      - name: literal
        uses: |
          actions/cache@${sha}
      - name: folded, keep
        uses: >+
          actions/cache@${sha}

      - name: folded, clip
        uses: >   # a comment on the header
          actions/cache@${sha}
      - name: plain, on the next line
        uses:
          actions/cache@${sha} # v5
      - name: container
        uses: >-
          docker://alpine@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
EOF
pin_check "${t}"
expect "folded: a full SHA, a local path and a digest-pinned container pass in every form" 0 ""

t="$(tree folded-fail)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  a:
    uses: >-
      example-org/.github/.github/workflows/reusable.yml@main
  c:
    steps:
      - uses: >-
          actions/checkout@v7
        with:
          persist-credentials: false
      - name: literal
        uses: |
          actions/cache@0123456
      - name: folded
        uses: >
          actions/setup-node@v6.4.0
      - name: plain, on the next line
        uses:
          actions/setup-python@v5 # ${sha}
      - name: no ref at all
        uses: >-
          actions/upload-artifact
      - name: pinned
        uses: >-
          actions/cache@${sha}
EOF
pin_check "${t}"
expect "folded: a branch, a tag, a short SHA and a missing ref fail in every form" 1 \
  ".github/workflows/a.yml 4 example-org/.github/.github/workflows/reusable.yml@main
.github/workflows/a.yml 8 actions/checkout@v7
.github/workflows/a.yml 13 actions/cache@0123456
.github/workflows/a.yml 16 actions/setup-node@v6.4.0
.github/workflows/a.yml 19 actions/setup-python@v5
.github/workflows/a.yml 22 actions/upload-artifact
"

# A folded value is one line. A second line cannot hide a ref from the check,
# and a header with nothing under it is not a pass.
t="$(tree folded-shape)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  c:
    steps:
      - name: two lines
        uses: >-
          actions/cache@${sha}
          actions/checkout@v7
      - name: nothing under it
        uses: >-
      - name: next step
        run: echo
EOF
pin_check "${t}"
expect "folded: a second value line and an empty value fail" 1 \
  ".github/workflows/a.yml 7 actions/checkout@v7
.github/workflows/a.yml 9 (no reference)
"

# The block ends where the indentation does: the next key is not read as part
# of the value, and the next `uses:` is still checked.
t="$(tree folded-end)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  c:
    steps:
      - uses: >-
          actions/checkout@${sha}
      - uses: actions/cache@v5
  d:
    uses: >-
      example-org/.github/.github/workflows/reusable.yml@${sha}
    with:
      ref: v1@v2
EOF
pin_check "${t}"
expect "folded: the value ends with its indentation" 1 \
  ".github/workflows/a.yml 6 actions/cache@v5
"

# Windows line endings do not hide a folded value.
t="$(tree folded-crlf)"
printf 'jobs:\r\n  c:\r\n    steps:\r\n      - uses: >-\r\n          actions/checkout@v7\r\n      - uses: >-\r\n          actions/cache@%s\r\n' "${sha}" \
  >"${t}/.github/workflows/a.yml"
pin_check "${t}"
expect "folded: CRLF line endings are read" 1 \
  ".github/workflows/a.yml 5 actions/checkout@v7
"

# Every file under the scan folder is read, composite actions included.
t="$(tree other-files)"
mkdir -p "${t}/.github/actions/build"
cat >"${t}/.github/actions/build/action.yml" <<EOF
runs:
  using: composite
  steps:
    - uses: >-
        actions/checkout@v7
EOF
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs: {}
EOF
pin_check "${t}"
expect "folded: a composite action under the scan folder is read" 1 \
  ".github/actions/build/action.yml 5 actions/checkout@v7
"

# ---- a bare `uses:`: comments, and a key that is not a reference ---------------

# A comment line between a bare `uses:` and its value is not the value. A
# `uses:` key that holds a list or a mapping is not a step or job reference
# (GitHub accepts only a string there), so it is not judged.
t="$(tree bare-uses)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  c:
    steps:
      - name: a comment, then a pinned reference
        uses:
          # pinned below
          actions/cache@${sha}
      - name: a comment, then a tag
        uses:
          # a comment
          actions/checkout@v7
      - name: not a reference
        uses: ./.github/actions/x
        with:
          uses:
            - a
            - b
          other:
            uses:
              key: value
          inline-list:
            uses: [a, b]
          inline-map:
            uses: { a: b }
EOF
pin_check "${t}"
expect "bare uses: a comment line is skipped; a list or a mapping is not a reference" 1 \
  ".github/workflows/a.yml 11 actions/checkout@v7
"

# ---- anchors, aliases and tags -------------------------------------------------

t="$(tree anchors)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  c:
    steps:
      - uses: &co actions/checkout@${sha}
      - uses: *co
      - uses: !!str actions/checkout@${sha}
      - uses:
          *co
      - uses:
          &again actions/cache@${sha}
EOF
pin_check "${t}"
expect "an anchor, an alias or a tag as the value fails, inline and on the next line" 1 \
  ".github/workflows/a.yml 4 &co
.github/workflows/a.yml 5 *co
.github/workflows/a.yml 6 !!str
.github/workflows/a.yml 8 *co
.github/workflows/a.yml 10 &again
"

# ---- every spelling of the key and the value ----------------------------------

t="$(tree spellings)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  c:
    steps:
      - { uses: actions/checkout@v4 }
      - { name: x, uses: actions/cache@${sha}, with: { a: b } }
      - "uses": actions/checkout@v5
      - 'uses': actions/cache@${sha}
      - uses : actions/checkout@v6
      - uses: "actions/checkout@
          v7"
      - uses: docker://alpine:3.8
      - uses: ./local
      - uses: docker://alpine@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
      - uses: actions/upload-artifact
      - { name: y, uses:
          actions/checkout@v8 }
EOF
pin_check "${t}"
expect "a flow mapping, a quoted key, a spaced key, a split quoted value and a value with no @ are read" 1 \
  ".github/workflows/a.yml 4 actions/checkout@v4
.github/workflows/a.yml 6 actions/checkout@v5
.github/workflows/a.yml 8 actions/checkout@v6
.github/workflows/a.yml 9 \"actions/checkout@
.github/workflows/a.yml 11 docker://alpine:3.8
.github/workflows/a.yml 14 actions/upload-artifact
.github/workflows/a.yml 15 (no reference)
"

# ---- quotes, and where the ref starts -----------------------------------------

t="$(tree quotes)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  c:
    steps:
      - uses: "actions/cache@${sha}"
      - uses: 'actions/cache@${sha}' # v5
      - uses: "actions/checkout@v7"
      - uses:
          "actions/cache@${sha}"
      - uses: "actions/cache @${sha}"
EOF
pin_check "${t}"
expect "one pair of surrounding quotes is taken off before judging" 1 \
  ".github/workflows/a.yml 6 actions/checkout@v7
.github/workflows/a.yml 9 actions/cache @${sha}
"

# The ref is everything after the FIRST @: a branch named x@<40 hex> is a
# branch.
t="$(tree first-at)"
cat >"${t}/.github/workflows/a.yml" <<EOF
jobs:
  c:
    steps:
      - uses: example-org/action@feature@${sha}
      - uses: >-
          example-org/action@v1@${sha}
EOF
pin_check "${t}"
expect "the ref starts at the first @" 1 \
  ".github/workflows/a.yml 4 example-org/action@feature@${sha}
.github/workflows/a.yml 6 example-org/action@v1@${sha}
"

# ---- files that are not YAML ----------------------------------------------------

# Read as on main: a reference with an @ on the \`uses:\` line, and nothing
# else. A bare \`uses:\` or a folded one in a Markdown file is prose or an
# example, and a workflow runner never reads it.
t="$(tree not-yaml)"
mkdir -p "${t}/.github/docs"
cat >"${t}/.github/docs/notes.md" <<EOF
# Notes

- uses:

A step that
uses: >-
  actions/checkout@v7

    uses: actions/checkout@v4
    uses: actions/cache@${sha}

uses: actions/checkout
EOF
printf 'jobs: {}\n' >"${t}/.github/workflows/a.yml"
pin_check "${t}"
expect "a file that is not YAML is read as on main: one-line references only" 1 \
  ".github/docs/notes.md 9 actions/checkout@v4
"

# ---- the scan folder -------------------------------------------------------------

rm -rf "${work}/no-dir"
mkdir -p "${work}/no-dir"
pin_check "${work}/no-dir"
if [ "${code}" -ne 0 ] && grep -q '^::error::.*is not a directory' "${work}/out"; then
  ok "a scan folder that does not exist fails"
else
  not_ok "a scan folder that does not exist fails" "exit code ${code}" "$(cat "${work}/out")"
fi

mkdir -p "${work}/no-dir/.github/workflows"
pin_check "${work}/no-dir"
if [ "${code}" -ne 0 ] && grep -q '^::error::.*holds no file' "${work}/out"; then
  ok "a scan folder that holds no file fails"
else
  not_ok "a scan folder that holds no file fails" "exit code ${code}" "$(cat "${work}/out")"
fi

# A folder with no `uses:` at all passes.
t="$(tree none)"
printf 'jobs: {}\n' >"${t}/.github/workflows/a.yml"
pin_check "${t}"
expect "a folder with no uses: passes" 0 ""

echo
echo "pin-check tests: ${passed} passed, ${failed} failed"
[ "${failed}" -eq 0 ]
