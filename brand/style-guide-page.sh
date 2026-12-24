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
#      (the frontmatter holds the title), and every relative address becomes
#      an absolute one on this repository's default branch.
#
# WHAT HAPPENS TO AN ADDRESS. Nothing relative is left in the page: an address
# is made absolute, or the build stops with exit 2 and a message that names
# the line of the source.
#
#   Made absolute:
#     - a link target, `[text](brand/mif-brand.css)`: the file's page on
#       github.com (`/blob/main/`, or `/tree/main/` for a target that ends
#       with `/`)
#     - an image target, `![alt](brand/logo.svg)`: the file's raw address
#       (raw.githubusercontent.com), also inside a link,
#       `[![alt](a.svg)](docs/b.md)`
#     - the same with spaces inside the parentheses, with the target in angle
#       brackets, with parentheses inside the target, and with a title
#   Left as they are: an anchor (`#...`), an address with a scheme
#   (`https:`, `mailto:`), and everything inside a fenced code block or an
#   inline code span. A code span may cross lines inside a paragraph; a
#   backtick run with no partner in its paragraph is plain text.
#   Refused (the build fails):
#     - a target that starts with `/`: it has no one meaning in this
#       repository and on a site
#     - a target with a `..` part: it leaves this repository
#     - an HTML `href` or `src` attribute with a relative address
#     - a reference-style definition, `[label]: path`, with a relative target:
#       nothing says whether an image or a link uses it
#     - a relative address in a block that starts with a line indented four or
#       more spaces: that is indented code or the text of a list item, and
#       this script cannot tell which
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
# This script does not check that the kept commit really holds those bytes: it
# has no access to the repository's history. The brand-sync workflow does,
# before it calls this script, and removes a lock whose commit does not.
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
# The page and the lock must be regular files: a symbolic link is refused, so
# nothing is written through one.
#
# Prints the path of each file it wrote, one per line, and nothing when both
# are current. With --check it writes nothing: it prints the files that would
# change and exits 1 if there is one.
#
# Exit codes: 0 done (or, with --check, current); 1 --check found a file to
# change; 2 called wrongly, could not run, or the guide holds an address this
# script refuses. Nothing is written on exit 2.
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
[ ! -L "${page}" ] || die "${page} is a symbolic link; the page must be a regular file"
[ ! -L "${lock}" ] || die "${lock} is a symbolic link; the lock must be a regular file"
[ -f "${page}" ] || die "page not found: ${page} (this script keeps a page's own frontmatter; it does not make a new page)"
[ ! -e "${lock}" ] || [ -f "${lock}" ] || die "${lock} is not a regular file"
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

# The guide is read in blocks: the lines between two blank lines, outside
# fenced code. A code span and a link are looked for inside one block, so
# either may cross a line.
cat >"${tmp}/guide.awk" <<'AWK'
function refuse(line, message) {
  printf "style-guide-page: %s:%d: %s\n", FILENAME, line, message >"/dev/stderr"
  refused = 1
  exit 2
}
function runlen(s, c,    n) {
  n = 0
  while (substr(s, n + 1, 1) == c) n++
  return n
}
function newlines(s,    n) { return gsub(/\n/, "\n", s) }
# closer: where a run of exactly k backticks starts in s, at or after `from`;
# 0 if there is none. That run closes a code span opened by a run of k.
function closer(s, from, k,    n, i, r) {
  n = length(s); i = from
  while (i <= n) {
    if (substr(s, i, 1) != "`") { i++; continue }
    r = runlen(substr(s, i), "`")
    if (r == k) return i
    i += r
  }
  return 0
}
# Is the address relative: not empty, not an anchor, no scheme?
function relative(d) {
  return !(d == "" || d ~ /^#/ || d ~ /^[A-Za-z][A-Za-z0-9+.-]*:/)
}
# The address as the page must carry it. kind is "image" or "link".
function fix(d, kind, line,    path) {
  if (!relative(d)) return d
  if (probe) refuse(line, "a relative address (" d ") in a block that starts with a line indented four or more spaces; that is indented code or list text, and it cannot be told which. Write an absolute address, or indent less")
  if (d ~ /^\//) refuse(line, "the address " d " starts with /; write it relative to the repository root, or as an absolute URL")
  while (d ~ /^\.\//) sub(/^\.\//, "", d)
  path = d; sub(/[#?].*$/, "", path)
  if (path == ".." || path ~ /^\.\.\// || path ~ /\/\.\.\// || path ~ /\/\.\.$/)
    refuse(line, "the address " d " has a .. part and leaves the repository; write an absolute URL")
  if (kind == "image") return raw d
  return base ((path == "" || path ~ /\/$/) ? "tree" : "blob") "/main/" d
}
# walk: one block, with every relative address in it made absolute.
function walk(s, first,    n, i, out, ch, c, k, at, seg, line, sp, t, j, d, nd, angle, title, q, m, pd, start, low, val) {
  n = length(s); i = 1; out = ""; line = first; sp = 0
  while (i <= n) {
    ch = substr(s, i, 1)
    if (ch == "\n") { line++; out = out ch; i++; continue }
    if (ch == "\\" && i < n) {
      if (substr(s, i + 1, 1) == "\n") line++
      out = out substr(s, i, 2); i += 2
      continue
    }
    if (ch == "`") {
      k = runlen(substr(s, i), "`")
      at = closer(s, i + k, k)
      if (at > 0) {
        # A code span: copied as it is, up to and with its closing run.
        seg = substr(s, i, at + k - i)
        line += newlines(seg); out = out seg; i = at + k
      } else {
        out = out substr(s, i, k); i += k
      }
      continue
    }
    if (ch == "[") {
      kinds[++sp] = (i > 1 && substr(s, i - 1, 1) == "!") ? "image" : "link"
      out = out ch; i++
      continue
    }
    if (ch == "]") {
      t = (sp > 0) ? kinds[sp--] : ""
      out = out ch; i++
      if (t == "" || substr(s, i, 1) != "(") continue
      # ( target "title" ), with optional space around each part.
      j = i + 1
      while (j <= n && substr(s, j, 1) ~ /[ \t\n]/) j++
      angle = 0
      if (substr(s, j, 1) == "<") {
        m = index(substr(s, j + 1), ">")
        if (m == 0 || index(substr(s, j + 1, m), "\n") > 0) continue
        d = substr(s, j + 1, m - 1); angle = 1; j = j + m + 1
      } else {
        pd = 0; start = j
        while (j <= n) {
          c = substr(s, j, 1)
          if (c == "\\" && j < n) { j += 2; continue }
          if (c ~ /[ \t\n]/) break
          if (c == "(") pd++
          else if (c == ")") { if (pd == 0) break; pd-- }
          j++
        }
        d = substr(s, start, j - start)
      }
      while (j <= n && substr(s, j, 1) ~ /[ \t\n]/) j++
      title = ""
      q = substr(s, j, 1)
      if (q == "\"" || q == "'" || q == "(") {
        if (q == "(") q = ")"
        m = index(substr(s, j + 1), q)
        if (m == 0) continue
        title = substr(s, j, m + 1); j = j + m + 1
        while (j <= n && substr(s, j, 1) ~ /[ \t\n]/) j++
      }
      # No closing parenthesis: this was not a link.
      if (substr(s, j, 1) != ")") continue
      nd = fix(d, t, line)
      seg = substr(s, i, j - i + 1)
      line += newlines(seg)
      # A target that needed no change is copied as it was written.
      if (nd != d) seg = "(" (angle ? "<" nd ">" : nd) (title != "" ? " " title : "") ")"
      out = out seg; i = j + 1
      continue
    }
    # An HTML address attribute is not rewritten: a relative one is refused.
    if ((ch == "h" || ch == "H" || ch == "s" || ch == "S") && (i == 1 || substr(s, i - 1, 1) !~ /[A-Za-z0-9_-]/)) {
      low = tolower(substr(s, i, 16))
      if (match(low, /^(href|src)[ \t]*=[ \t]*/)) {
        val = substr(s, i + RLENGTH)
        q = substr(val, 1, 1)
        if (q == "\"" || q == "'") {
          val = substr(val, 2); m = index(val, q)
          if (m > 0) val = substr(val, 1, m - 1)
        } else {
          m = match(val, /[ \t\n>]/)
          if (m > 0) val = substr(val, 1, m - 1)
        }
        if (relative(val)) refuse(line, "an HTML href or src attribute with a relative address (" val "); write an absolute URL, or a Markdown link")
      }
    }
    out = out ch; i++
  }
  return out
}
# flush: write the block that just ended.
function flush(    i, s, d, out) {
  if (nblock == 0) return
  for (i = 1; i <= nblock; i++) {
    # [label]: target. A footnote, [^1]: text, is not a link definition.
    if (block[i] ~ /^ ? ? ?\[[^]^][^]]*\]:/) {
      d = block[i]; sub(/^ ? ? ?\[[^]]*\]:[ \t]*/, "", d); sub(/[ \t].*$/, "", d)
      sub(/^</, "", d); sub(/>$/, "", d)
      if (d == "" || relative(d)) refuse(blockline + i - 1, "a reference-style link definition with a relative target (" d "); write the link inline, or the target as an absolute URL")
    }
  }
  s = block[1]
  for (i = 2; i <= nblock; i++) s = s "\n" block[i]
  # Indented four or more: copied as it is, once it is known to hold no
  # relative address (walk refuses one while probe is set).
  probe = (block[1] ~ /^(    |\t)/)
  out = walk(s, blockline)
  print (probe ? s : out)
  probe = 0
  nblock = 0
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
      flush()
      fence = c; flen = runlen(t, c); print line; next
    }
  } else {
    if (c == fence && runlen(t, c) >= flen && substr(t, runlen(t, c) + 1) ~ /^[ \t\r]*$/) { fence = ""; flen = 0 }
    print line; next
  }
  if (line ~ /^[ \t\r]*$/) { flush(); print line; next }
  if (nblock == 0) blockline = FNR
  block[++nblock] = line
}
END {
  if (refused) exit 2
  flush()
}
AWK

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
} >"${tmp}/page"
# A refused address stops here, before anything is written: awk has named the
# line on stderr.
awk -v base="${base}/" -v raw="https://raw.githubusercontent.com/${repo}/main/" \
  -f "${tmp}/guide.awk" "${source_file}" >>"${tmp}/page" || exit 2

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
