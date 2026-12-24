#!/usr/bin/env bash
# Tests for brand/style-guide-page.sh: given a source file and an existing
# page, it writes the new page and the lock; a second run writes nothing; a
# page edited by hand is found and written again.
#
# Everything is invented here and nothing is fetched. One test also builds the
# page from the real STYLE-GUIDE.md of this checkout and checks that no
# relative link is left in it.
#
# Usage: bash brand/tests/style-guide-page-tests.sh   (also run by run.sh)

set -euo pipefail
export LC_ALL=C

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="${here}/../style-guide-page.sh"
guide="${here}/../../STYLE-GUIDE.md"

work="$(mktemp -d "${TMPDIR:-/tmp}/style-guide-page-tests.XXXXXX")"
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

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

repo="example-org/.github"
c1="1111111111111111111111111111111111111111"
c2="2222222222222222222222222222222222222222"

# The source: a title, relative links of each kind, and the places a link
# must be left alone.
cat >"${work}/source-1.md" <<'SRC'
# Example style guide

The rules. [ADR-014](docs/adr/ADR-014-org-style-standard.md) records them.

| File | Holds |
| --- | --- |
| [`brand/skill/assets/`](brand/skill/assets/) | The logo |
| [`brand/mif-brand.css`](./brand/mif-brand.css "the stylesheet") | The stylesheet |

See [How copies are
updated](#how-copies-are-updated), [the site](https://example.org/a/),
[a root path](/docs/) and [a section](docs/README.md#plans).

A code span is data: `[text](brand/x.md)`, and so is a lone ` backtick
before [a link](brand/banned-words.txt).

```markdown
[![CI](...)](...)
[text](brand/in-a-fence.md)
```

# Not the title

## How copies are updated

Done.
SRC
sed 's/^Done\.$/Done, again./' "${work}/source-1.md" >"${work}/source-2.md"

frontmatter='---
title: Example style guide
description: A page with its own frontmatter.
sidebar:
  order: 3
---'

new_page() {
  mkdir -p "${work}/$1"
  printf '%s\n\nOld text.\n' "${frontmatter}" >"${work}/$1/style-guide.md"
}

# build <dir> <source> <commit> [--check]: output in ${work}/out, exit code in
# `code`.
build() {
  code=0
  # shellcheck disable=SC2086 # $4 is --check or nothing
  bash "${script}" ${4:-} "$2" "${work}/$1/style-guide.md" "${work}/$1/style-guide.md.lock" "${repo}" "$3" \
    >"${work}/out" 2>&1 || code=$?
}

check() {
  local label="$1"
  shift
  if "$@"; then
    ok "${label}"
  else
    not_ok "${label}" "exit code of the script: ${code}" "output:" "$(cat "${work}/out")"
  fi
}
exited() { [ "${code}" -eq "$1" ]; }
wrote() { [ "$(cat "${work}/out")" = "$1" ]; }
page_has() { grep -Fq -- "$2" "${work}/$1/style-guide.md"; }
page_lacks() { ! grep -Fq -- "$2" "${work}/$1/style-guide.md"; }

# ---- a first run writes the page and the lock ----------------------------------

new_page a
build a "${work}/source-1.md" "${c1}"
check "first run: the script succeeds" exited 0
check "first run: it names the page and the lock as written" wrote "${work}/a/style-guide.md
${work}/a/style-guide.md.lock"

want_lock="$(printf '{\n  "source": "%s",\n  "path": "STYLE-GUIDE.md",\n  "commit": "%s",\n  "sha256": "%s"\n}' \
  "${repo}" "${c1}" "$(sha256_of "${work}/source-1.md")")"
if [ "$(cat "${work}/a/style-guide.md.lock")" = "${want_lock}" ]; then
  ok "first run: the lock records source, path, commit and the source file's sha256"
else
  not_ok "first run: the lock records source, path, commit and the source file's sha256" "$(cat "${work}/a/style-guide.md.lock")"
fi

if [ "$(sed -n '1,6p' "${work}/a/style-guide.md")" = "${frontmatter}" ]; then
  ok "first run: the page keeps its own frontmatter"
else
  not_ok "first run: the page keeps its own frontmatter" "$(sed -n '1,8p' "${work}/a/style-guide.md")"
fi
check "first run: the old body is gone" page_lacks a 'Old text.'
check "first run: the title line is left out" page_lacks a '# Example style guide'
check "first run: a later line that starts with # is kept" page_has a '# Not the title'
check "first run: the note names the commit, short and in full" page_has a \
  "[\`1111111\`](https://github.com/${repo}/blob/${c1}/STYLE-GUIDE.md)."
check "first run: a relative link becomes a link to the default branch" page_has a \
  "[ADR-014](https://github.com/${repo}/blob/main/docs/adr/ADR-014-org-style-standard.md) records them."
check "first run: a link to a folder uses /tree/" page_has a \
  "(https://github.com/${repo}/tree/main/brand/skill/assets/)"
check "first run: a leading ./ is dropped and a title is kept" page_has a \
  "(https://github.com/${repo}/blob/main/brand/mif-brand.css \"the stylesheet\")"
check "first run: a fragment stays on a rewritten link" page_has a \
  "(https://github.com/${repo}/blob/main/docs/README.md#plans)"
check "first run: an anchor is left alone" page_has a 'updated](#how-copies-are-updated)'
check "first run: an absolute URL is left alone" page_has a '[the site](https://example.org/a/)'
check "first run: a root-relative path is left alone" page_has a '[a root path](/docs/)'
# shellcheck disable=SC2016 # the backticks are Markdown
check "first run: a link inside a code span is left alone" page_has a '`[text](brand/x.md)`'
check "first run: a lone backtick does not hide the link after it" page_has a \
  "[a link](https://github.com/${repo}/blob/main/brand/banned-words.txt)"
check "first run: fenced code is left alone" page_has a '[text](brand/in-a-fence.md)'
check "first run: fenced code is left alone (the README example)" page_has a '[![CI](...)](...)'

# ---- a second run is a no-op ----------------------------------------------------

cp "${work}/a/style-guide.md" "${work}/a.page"
cp "${work}/a/style-guide.md.lock" "${work}/a.lock"
build a "${work}/source-1.md" "${c1}"
check "second run: the script succeeds and writes nothing" wrote ""
check "second run: exit 0" exited 0

# A later commit that did not change the guide: the lock still names a commit
# that holds these bytes, so nothing is written.
build a "${work}/source-1.md" "${c2}"
check "same source at a later commit: nothing is written" wrote ""
if cmp -s "${work}/a/style-guide.md" "${work}/a.page" && cmp -s "${work}/a/style-guide.md.lock" "${work}/a.lock"; then
  ok "same source at a later commit: the page and the lock are unchanged"
else
  not_ok "same source at a later commit: the page and the lock are unchanged"
fi

build a "${work}/source-1.md" "${c2}" --check
check "--check on a current page: exit 0, nothing named" exited 0

# ---- an edited body is detected -------------------------------------------------

printf 'A line someone added by hand.\n' >>"${work}/a/style-guide.md"
build a "${work}/source-1.md" "${c2}" --check
check "edited body, --check: exit 1" exited 1
check "edited body, --check: the page is named" wrote "${work}/a/style-guide.md"
check "edited body, --check: nothing is written" page_has a 'A line someone added by hand.'
build a "${work}/source-1.md" "${c2}"
check "edited body: the page is written again" wrote "${work}/a/style-guide.md"
if cmp -s "${work}/a/style-guide.md" "${work}/a.page" && cmp -s "${work}/a/style-guide.md.lock" "${work}/a.lock"; then
  ok "edited body: the page is back to what the lock's commit gives, and the lock is unchanged"
else
  not_ok "edited body: the page is back to what the lock's commit gives, and the lock is unchanged"
fi

# A change to the page's own frontmatter is the site's to make: it is kept.
sed 's/^  order: 3$/  order: 9/' "${work}/a/style-guide.md" >"${work}/a/next" && mv "${work}/a/next" "${work}/a/style-guide.md"
build a "${work}/source-1.md" "${c2}"
check "edited frontmatter: nothing is written" wrote ""
check "edited frontmatter: the change is kept" page_has a '  order: 9'

# ---- a changed source -----------------------------------------------------------

build a "${work}/source-2.md" "${c2}"
check "changed source: the page and the lock are written" wrote "${work}/a/style-guide.md
${work}/a/style-guide.md.lock"
check "changed source: the page holds the new text" page_has a 'Done, again.'
check "changed source: the note names the new commit" page_has a "/blob/${c2}/STYLE-GUIDE.md)."
check "changed source: the frontmatter is still the page's own" page_has a '  order: 9'
if grep -Fq "\"commit\": \"${c2}\"" "${work}/a/style-guide.md.lock" &&
  grep -Fq "\"sha256\": \"$(sha256_of "${work}/source-2.md")\"" "${work}/a/style-guide.md.lock"; then
  ok "changed source: the lock records the new commit and sha256"
else
  not_ok "changed source: the lock records the new commit and sha256" "$(cat "${work}/a/style-guide.md.lock")"
fi

# ---- a lock that does not describe this source is replaced ---------------------

new_page b
printf '{\n  "source": "someone-else/.github",\n  "path": "STYLE-GUIDE.md",\n  "commit": "%s",\n  "sha256": "%s"\n}\n' \
  "${c1}" "$(sha256_of "${work}/source-1.md")" >"${work}/b/style-guide.md.lock"
build b "${work}/source-1.md" "${c2}"
if grep -Fq "\"source\": \"${repo}\"" "${work}/b/style-guide.md.lock" && grep -Fq "\"commit\": \"${c2}\"" "${work}/b/style-guide.md.lock"; then
  ok "a lock from another source is replaced, with the commit given"
else
  not_ok "a lock from another source is replaced, with the commit given" "$(cat "${work}/b/style-guide.md.lock")"
fi

# ---- what the script refuses ----------------------------------------------------

mkdir -p "${work}/c"
build c "${work}/source-1.md" "${c1}"
check "no page: exit 2, the script does not make one" exited 2
printf 'No frontmatter here.\n' >"${work}/c/style-guide.md"
build c "${work}/source-1.md" "${c1}"
check "a page without frontmatter: exit 2" exited 2
check "a page without frontmatter: it is left as it was" page_has c 'No frontmatter here.'
printf -- '---\ntitle: never closed\n' >"${work}/c/style-guide.md"
build c "${work}/source-1.md" "${c1}"
check "a page whose frontmatter never closes: exit 2" exited 2
new_page d
build d "${work}/source-1.md" "1111111"
check "a short commit: exit 2" exited 2
build d "${work}/no-such-file.md" "${c1}"
check "no source file: exit 2" exited 2
check "refused runs write no lock" test ! -e "${work}/d/style-guide.md.lock"

# ---- the real guide -------------------------------------------------------------

new_page real
build real "${guide}" "${c1}"
check "the real STYLE-GUIDE.md: the script succeeds" exited 0
# Outside fenced code and code spans, every link target is an anchor or an
# absolute URL. Checked with a reading of its own, not the script's.
left="$(awk '
  /^[ \t]*```/ { fence = !fence; next }
  fence { next }
  {
    line = $0
    gsub(/``[^`]*`[^`]*`[^`]*``/, "", line); gsub(/`[^`]*`/, "", line)
    while ((i = index(line, "](")) > 0) {
      line = substr(line, i + 2)
      if (line !~ /^(#|https:\/\/)/) print FNR ": " line
    }
  }' "${work}/real/style-guide.md")"
if [ -z "${left}" ]; then
  ok "the real STYLE-GUIDE.md: no relative link is left in the page"
else
  not_ok "the real STYLE-GUIDE.md: no relative link is left in the page" "${left}"
fi
titles="$(awk '/^[ \t]*```/ { fence = !fence; next } !fence && /^# / { print FNR ": " $0 }' "${work}/real/style-guide.md")"
if [ -z "${titles}" ]; then
  ok "the real STYLE-GUIDE.md: the page has no title line outside fenced code"
else
  not_ok "the real STYLE-GUIDE.md: the page has no title line outside fenced code" "${titles}"
fi

echo
echo "style-guide-page tests: ${passed} passed, ${failed} failed"
[ "${failed}" -eq 0 ]
