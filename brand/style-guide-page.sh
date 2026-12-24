#!/usr/bin/env bash
# style-guide-page: build a site's page that publishes STYLE-GUIDE.md, and the
# lock file beside it.
#
# A site cannot serve STYLE-GUIDE.md as it is: the page needs its own
# frontmatter, and the guide's links are relative to this repository. The page
# is made of three parts, in this order:
#
#   1. The page's own frontmatter, kept exactly as the existing page has it.
#      This script never writes or changes it, so the page must exist and open
#      with a `---` block.
#   2. A "Source" note naming the commit of this repository the text is from.
#   3. The guide, changed in two ways only: the `# ` title line is left out
#      (the frontmatter holds the title), and every relative link target,
#      `](brand/mif-brand.css)`, becomes an absolute link to this repository's
#      default branch on github.com (`/blob/main/`, or `/tree/main/` for a
#      target that ends with `/`). Anchors (`#...`), absolute URLs and
#      root-relative paths stay as they are. So does anything inside a fenced
#      code block or an inline code span. Only inline links are rewritten: the
#      guide uses no reference-style links.
#
# The lock has the same four fields as a stylesheet lock:
#
#   { "source": "<owner/name>", "path": "STYLE-GUIDE.md",
#     "commit": "<40-char sha>", "sha256": "<digest of STYLE-GUIDE.md there>" }
#
# `sha256` is the digest of the SOURCE file, STYLE-GUIDE.md at `commit`, not of
# the page: the page is not a byte copy. Check a lock by hand with
# `git show <commit>:STYLE-GUIDE.md | shasum -a 256`.
#
# When the existing lock already records this source digest, its commit is
# kept: it still names a commit that holds these bytes, and the page is built
# with it. So a second run changes nothing, and so does a run at a later commit
# that did not change the guide. A page whose text was edited by hand no longer
# equals what is built, and is written again.
#
# Usage:
#   style-guide-page.sh [--check] <source file> <page> <lock> <owner/name> <commit>
#
#   <source file>  STYLE-GUIDE.md, as it is at <commit>
#   <page>         the page to write; it must exist, with frontmatter
#   <lock>         the lock file to write; it may be missing
#   <owner/name>   the repository the guide lives in
#   <commit>       the commit the source file was read at (40 hex digits)
#
# Prints the path of each file it wrote, one per line, and nothing when both
# are current. With --check it writes nothing: it prints the files that would
# change and exits 1 if there is one.
#
# Exit codes: 0 done (or, with --check, current); 1 --check found a file to
# change; 2 called wrongly or could not run.
#
# Dependencies: bash (3.2 or later), awk, sed, cmp, and sha256sum or shasum.
# The awk program uses no interval expressions, so it runs under mawk, gawk
# and BSD awk alike. Everything runs with LC_ALL=C.

set -euo pipefail
export LC_ALL=C

readonly SOURCE_PATH="STYLE-GUIDE.md"

die() {
  echo "style-guide-page: $*" >&2
  exit 2
}

check=0
if [ "${1:-}" = "--check" ]; then
  check=1
  shift
fi
[ "$#" -eq 5 ] || die "usage: style-guide-page.sh [--check] <source file> <page> <lock> <owner/name> <commit>"
source_file="$1"
page="$2"
lock="$3"
repo="$4"
commit="$5"

[ -f "${source_file}" ] || die "source file not found: ${source_file}"
[ -f "${page}" ] || die "page not found: ${page} (this script keeps a page's own frontmatter; it does not make a new page)"
printf '%s' "${repo}" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' || die "not an owner/name: ${repo}"
printf '%s' "${commit}" | grep -Eq '^[0-9a-f]{40}$' || die "not a 40-character commit sha: ${commit}"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/style-guide-page.XXXXXX")"
trap 'rm -rf "${tmp}"' EXIT

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# json_string <key> <file>: the string value of a top-level key in a flat JSON
# object, or nothing.
json_string() {
  tr -d '\n\r' <"$2" |
    sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
}

digest="$(sha256_of "${source_file}")"

# The commit the page names: the lock's, while the lock still describes this
# source; otherwise the commit given.
page_commit="${commit}"
if [ -f "${lock}" ]; then
  if [ "$(json_string source "${lock}")" = "${repo}" ] &&
    [ "$(json_string path "${lock}")" = "${SOURCE_PATH}" ] &&
    [ "$(json_string sha256 "${lock}")" = "${digest}" ]; then
    locked="$(json_string commit "${lock}")"
    if printf '%s' "${locked}" | grep -Eq '^[0-9a-f]{40}$'; then
      page_commit="${locked}"
    fi
  fi
fi

# ---- 1. the page's own frontmatter ---------------------------------------------

awk '
  { line = $0; sub(/\r$/, "", line) }
  NR == 1 { if (line != "---") exit 3; print; next }
  { print }
  line == "---" { closed = 1; exit }
  END { if (!closed) exit 3 }' "${page}" >"${tmp}/frontmatter" ||
  die "${page} does not open with a frontmatter block (--- ... ---); this script keeps a page's own frontmatter and does not write one"

# ---- 2 and 3. the note and the guide -------------------------------------------

base="https://github.com/${repo}"
# shellcheck disable=SC2016 # the backticks below are Markdown, not a command
{
  cat "${tmp}/frontmatter"
  printf '\n'
  printf ':::note[Source]\n'
  printf 'This page publishes\n'
  printf '[`%s`](%s/blob/main/%s)\n' "${SOURCE_PATH}" "${base}" "${SOURCE_PATH}"
  printf 'from the `%s` repository, as it stood at commit\n' "${repo#*/}"
  printf '[`%s`](%s/blob/%s/%s).\n' "$(printf '%s' "${page_commit}" | cut -c1-7)" "${base}" "${page_commit}" "${SOURCE_PATH}"
  printf 'That file is the source. Change the rules there, not here. Where the text\n'
  printf 'says "this repository", it means `%s`.\n' "${repo#*/}"
  printf ':::\n'
  printf '\n'
  awk -v base="${base}/" '
    function runlen(s, c,    n) {
      n = 0
      while (substr(s, n + 1, 1) == c) n++
      return n
    }
    # Does s hold a run of exactly k backticks? (The closer of a code span.)
    function has_closer(s, k,    i, n, r) {
      n = length(s); i = 1
      while (i <= n) {
        if (substr(s, i, 1) != "`") { i++; continue }
        r = runlen(substr(s, i), "`")
        if (r == k) return 1
        i += r
      }
      return 0
    }
    # A link target as the page must carry it. A target may be followed by a
    # title: (path "title").
    function absolute(t,    sp, tail, path) {
      tail = ""
      sp = index(t, " ")
      if (sp > 0) { tail = substr(t, sp); t = substr(t, 1, sp - 1) }
      if (t == "" || t ~ /^#/ || t ~ /^\// || t ~ /^</ || t ~ /^[A-Za-z][A-Za-z0-9+.-]*:/) return t tail
      sub(/^\.\//, "", t)
      path = t; sub(/[#?].*$/, "", path)
      return base (path ~ /\/$/ ? "tree" : "blob") "/main/" t tail
    }
    {
      line = $0
      if (!started) {
        # The title line, and the blank lines around it, are left out.
        if (line ~ /^[ \t\r]*$/) next
        started = 1
        if (!titled && line ~ /^# /) { titled = 1; started = 0; next }
      }
      # Fenced code is an example, not a link: copied as it is.
      t = line; sub(/^[ \t>]*/, "", t)
      c = substr(t, 1, 1)
      if (fence == "") {
        if ((c == "`" || c == "~") && runlen(t, c) >= 3 &&
            !(c == "`" && index(substr(t, runlen(t, c) + 1), "`") > 0)) {
          fence = c; flen = runlen(t, c); print line; next
        }
      } else {
        if (c == fence && runlen(t, c) >= flen && substr(t, runlen(t, c) + 1) ~ /^[ \t\r]*$/) { fence = ""; flen = 0 }
        print line; next
      }
      out = ""; s = line; open = 0
      while (s != "") {
        ch = substr(s, 1, 1)
        if (ch == "`") {
          k = runlen(s, "`")
          if (open == 0) { if (has_closer(substr(s, k + 1), k)) open = k }
          else if (open == k) open = 0
          out = out substr(s, 1, k); s = substr(s, k + 1)
          continue
        }
        if (open == 0 && substr(s, 1, 2) == "](") {
          rest = substr(s, 3); e = index(rest, ")")
          if (e > 0) {
            out = out "](" absolute(substr(rest, 1, e - 1)) ")"
            s = substr(rest, e + 1)
            continue
          }
        }
        out = out ch; s = substr(s, 2)
      }
      print out
    }' "${source_file}"
} >"${tmp}/page"

printf '{\n  "source": "%s",\n  "path": "%s",\n  "commit": "%s",\n  "sha256": "%s"\n}\n' \
  "${repo}" "${SOURCE_PATH}" "${page_commit}" "${digest}" >"${tmp}/lock"

# ---- write what differs ----------------------------------------------------------

stale=0
if ! cmp -s "${tmp}/page" "${page}"; then
  stale=1
  [ "${check}" -eq 1 ] || cp "${tmp}/page" "${page}"
  printf '%s\n' "${page}"
fi
if [ ! -f "${lock}" ] || ! cmp -s "${tmp}/lock" "${lock}"; then
  stale=1
  [ "${check}" -eq 1 ] || cp "${tmp}/lock" "${lock}"
  printf '%s\n' "${lock}"
fi
if [ "${check}" -eq 1 ] && [ "${stale}" -eq 1 ]; then
  exit 1
fi
exit 0
