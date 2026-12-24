#!/usr/bin/env bash
# style-gate: the org style check (STYLE-GUIDE.md, PRD requirement 7).
#
# Runs six checks over the git-tracked files of one repository and reports
# every failure as a GitHub Actions annotation:
#
#   ::error file=<file>,line=<line>::<rule-id>: <message>
#
# It reports all failures, then exits 1. Exit 0 means the repository passes.
# Exit 2 means the script was called wrongly or could not run.
#
# Usage:
#   style-gate.sh [--only <rule-id>[,<rule-id>...]]... [<repo-root>]
#
# Rules:
#   brand-css-copy   a site's mif-brand.css copy matches its lock file and the
#                    canonical file at the commit the lock records, and that
#                    commit is on the canonical repository's default branch
#   hex-color        no hard-coded hex color in site source outside mif-brand.css
#   banned-word      no banned word in README.md or docs prose
#   adr-location     decision records live at docs/adr/ADR-NNN-kebab-title.md
#   docs-folders     the Diataxis folders are named tutorials, how-to,
#                    reference, explanation, and none is empty
#   required-files   the root files every repository carries are present
#
# Environment:
#   STYLE_GATE_BANNED_WORDS    banned-word list (default: banned-words.txt
#                              beside this script)
#   STYLE_GATE_CANONICAL_FILE  a local file to use as the canonical
#                              mif-brand.css at every commit. For tests and
#                              offline runs: the lock's commit is neither
#                              fetched nor checked against the default branch.
#   STYLE_GATE_CANONICAL_GIT   a local clone of the canonical repository. The
#                              commit must be an ancestor of its default branch
#                              (`git merge-base --is-ancestor`); the file is
#                              read with `git show <commit>:<path>`.
#   STYLE_GATE_CANONICAL_BRANCH  with STYLE_GATE_CANONICAL_GIT only: the ref to
#                              treat as the default branch (default:
#                              origin/HEAD, then origin/main, then main). This
#                              is how a lock that pins a commit not yet merged
#                              is tried locally: name the branch that holds it.
#   GH_TOKEN / GITHUB_TOKEN    sent, when set, with the GitHub API requests
#                              that check the lock's commit and read the
#                              canonical file. Without one they are anonymous.
#   GITHUB_API_URL             the API root (default https://api.github.com)
#
# The reusable workflow sets none of the three STYLE_GATE_CANONICAL_* hooks: in
# CI a lock's commit is always checked against the real default branch.
#
# Dependencies: bash (3.2 or later), git, grep, sed, awk, curl, and sha256sum
# or shasum. The awk programs use no interval expressions, so they run under
# mawk, gawk and BSD awk alike.

set -euo pipefail

readonly CANONICAL_REPO="modeled-information-format/.github"
readonly CANONICAL_PATH="brand/mif-brand.css"
readonly ALL_RULES="brand-css-copy hex-color banned-word adr-location docs-folders required-files"

usage() {
  sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() {
  echo "style-gate: $*" >&2
  exit 2
}

# ---- arguments ---------------------------------------------------------------

only=""
root=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --only)
      [ "$#" -ge 2 ] || die "--only needs a rule id"
      only="${only} ${2//,/ }"
      shift 2
      ;;
    --only=*)
      value="${1#--only=}"
      only="${only} ${value//,/ }"
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      ;;
    -*)
      die "unknown option: $1"
      ;;
    *)
      [ -z "${root}" ] || die "more than one repo root given"
      root="$1"
      shift
      ;;
  esac
done

for rule in ${only}; do
  case " ${ALL_RULES} " in
    *" ${rule} "*) ;;
    *) die "unknown rule id: ${rule} (rules: ${ALL_RULES})" ;;
  esac
done
[ -n "${only}" ] || only="${ALL_RULES}"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
banned_words="${STYLE_GATE_BANNED_WORDS:-${script_dir}/banned-words.txt}"
case "${banned_words}" in
  /*) ;;
  *) banned_words="$(pwd)/${banned_words}" ;;
esac
canonical_file="${STYLE_GATE_CANONICAL_FILE:-}"
if [ -n "${canonical_file}" ]; then
  case "${canonical_file}" in
    /*) ;;
    *) canonical_file="$(pwd)/${canonical_file}" ;;
  esac
fi
canonical_git="${STYLE_GATE_CANONICAL_GIT:-}"
if [ -n "${canonical_git}" ]; then
  case "${canonical_git}" in
    /*) ;;
    *) canonical_git="$(pwd)/${canonical_git}" ;;
  esac
fi
canonical_branch="${STYLE_GATE_CANONICAL_BRANCH:-}"
api_url="${GITHUB_API_URL:-https://api.github.com}"

cd "${root:-.}" || die "cannot enter ${root}"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "$(pwd) is not a git work tree"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/style-gate.XXXXXX")"
trap 'rm -rf "${tmp}"' EXIT

# Every check reads this list and nothing else: the tracked files, one per line,
# relative to the folder the gate is run in.
git -c core.quotePath=false ls-files >"${tmp}/files"
findings="${tmp}/findings"
: >"${findings}"

# ---- helpers -----------------------------------------------------------------

# Escape a value for an annotation property (file=...).
escape_property() {
  printf '%s' "$1" | sed -e 's/%/%25/g' -e 's/,/%2C/g' -e 's/:/%3A/g'
}

# fail <file> <line> <rule-id> <message>
fail() {
  printf '::error file=%s,line=%s::%s: %s\n' "$(escape_property "$1")" "$2" "$3" "$4" >>"${findings}"
}

is_tracked() {
  grep -Fxq -- "$1" "${tmp}/files"
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# Run an awk program over a list of files (one per line), in batches.
# awk_over <list> <awk args...>
awk_over() {
  local list="$1"
  shift
  [ -s "${list}" ] || return 0
  # Prefix ./ so that a file name holding `=` is not read as an assignment.
  sed 's|^|./|' "${list}" | tr '\n' '\0' | xargs -0 awk "$@" >>"${findings}" ||
    die "awk failed while scanning files"
}

# Keep only the files that still exist in the work tree.
existing() {
  local f
  while IFS= read -r f; do
    if [ -f "${f}" ]; then printf '%s\n' "${f}"; fi
  done
}

# ---- 1. brand-css-copy -------------------------------------------------------

# json_string <key> <file>: the string value of a top-level key in a flat JSON
# object, or nothing.
json_string() {
  tr -d '\n\r' <"$2" |
    sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
}

# line_of <key> <file>: the line a key is on, or 1.
line_of() {
  local n
  n="$(grep -n "\"$1\"" "$2" | head -n 1 | cut -d: -f1 || true)"
  printf '%s' "${n:-1}"
}

# api_get <path> <dest> [<accept>]: GET a GitHub API path into a file, asking
# for the given media type. Fails on any HTTP error.
api_get() {
  local token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
  if [ -n "${token}" ]; then
    curl -fsSL --retry 3 \
      -H "Authorization: Bearer ${token}" \
      -H "Accept: ${3:-application/vnd.github+json}" \
      -H "X-GitHub-Api-Version: 2022-11-28" \
      -o "$2" "${api_url}/$1"
  else
    curl -fsSL --retry 3 \
      -H "Accept: ${3:-application/vnd.github+json}" \
      -H "X-GitHub-Api-Version: 2022-11-28" \
      -o "$2" "${api_url}/$1"
  fi
}

# local_default_ref: the ref that stands for the default branch in the local
# clone STYLE_GATE_CANONICAL_GIT, or nothing.
local_default_ref() {
  local ref
  for ref in "${canonical_branch}" \
    "$(git -C "${canonical_git}" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || true)" \
    origin/main main; do
    [ -n "${ref}" ] || continue
    if git -C "${canonical_git}" rev-parse -q --verify "${ref}^{commit}" >/dev/null 2>&1; then
      printf '%s' "${ref}"
      return 0
    fi
    # A branch that was named but does not exist is an error, not a fallback.
    [ "${ref}" != "${canonical_branch}" ] || return 0
  done
}

# commit_on_default_branch <commit>: is the commit reachable from the default
# branch of the canonical repository? A commit of an unmerged branch or of a
# fork is served by the contents API like any other, so the file at a lock's
# commit is trusted only after this says yes.
#
# Prints one word: `yes`, `no` (it exists but is not on the default branch) or
# `unknown` (the check could not be made), then a detail for the message.
commit_on_default_branch() {
  local commit="$1" branch status out
  out="${tmp}/reach-${commit}.json"
  if [ -n "${canonical_file}" ]; then
    echo "yes local-file"
    return 0
  fi
  if [ -n "${canonical_git}" ]; then
    branch="$(local_default_ref)"
    if [ -z "${branch}" ]; then
      echo "unknown no default branch found in ${canonical_git}"
    elif ! git -C "${canonical_git}" cat-file -e "${commit}^{commit}" 2>/dev/null; then
      echo "unknown ${canonical_git} has no such commit"
    elif git -C "${canonical_git}" merge-base --is-ancestor "${commit}" "${branch}" 2>/dev/null; then
      echo "yes ${branch}"
    else
      echo "no ${branch}"
    fi
    return 0
  fi
  if [ -z "${default_branch:-}" ]; then
    if api_get "repos/${CANONICAL_REPO}" "${tmp}/repo.json"; then
      default_branch="$(tr -d '\n\r' <"${tmp}/repo.json" |
        sed -n 's/.*"default_branch"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
    fi
    if [ -z "${default_branch:-}" ]; then
      echo "unknown the default branch of ${CANONICAL_REPO} could not be read"
      return 0
    fi
  fi
  # base...head: `behind` or `identical` means head (the lock's commit) holds
  # nothing the default branch lacks, so it is on it. `ahead` and `diverged`
  # mean it is not. The four words are matched as a set because other objects
  # in the response have a "status" of their own (a file's is `modified`).
  if ! api_get "repos/${CANONICAL_REPO}/compare/${default_branch}...${commit}?per_page=1" "${out}"; then
    echo "unknown the compare request for ${default_branch}...${commit} failed (no such commit, or the API is unreachable)"
    return 0
  fi
  status="$(grep -oE '"status"[[:space:]]*:[[:space:]]*"(behind|identical|ahead|diverged)"' "${out}" |
    head -n 1 | sed 's/.*"\([a-z]*\)"$/\1/' || true)"
  case "${status}" in
    behind | identical) echo "yes ${default_branch}" ;;
    ahead | diverged) echo "no ${default_branch}" ;;
    *) echo "unknown the compare response for ${default_branch}...${commit} has no status" ;;
  esac
}

# fetch_canonical <commit> <dest>: write the canonical stylesheet at a commit.
fetch_canonical() {
  local commit="$1" dest="$2"
  if [ -n "${canonical_file}" ]; then
    [ -f "${canonical_file}" ] || return 1
    cp "${canonical_file}" "${dest}"
    return 0
  fi
  if [ -n "${canonical_git}" ]; then
    git -C "${canonical_git}" show "${commit}:${CANONICAL_PATH}" >"${dest}" 2>/dev/null
    return $?
  fi
  api_get "repos/${CANONICAL_REPO}/contents/${CANONICAL_PATH}?ref=${commit}" "${dest}" \
    "application/vnd.github.raw+json"
}

check_brand_css_copy() {
  local rule="brand-css-copy" copy lock source path commit sha actual canon ok reach
  default_branch=""

  # The canonical repository holds the file itself, not a copy of it.
  if is_tracked "brand/style-gate.sh" || [ "${GITHUB_REPOSITORY:-}" = "${CANONICAL_REPO}" ]; then
    if ! is_tracked "${CANONICAL_PATH}"; then
      fail "${CANONICAL_PATH}" 1 "${rule}" "the canonical stylesheet ${CANONICAL_PATH} is missing"
    fi
  fi

  for copy in src/styles/mif-brand.css site/src/styles/mif-brand.css; do
    is_tracked "${copy}" || continue
    [ -f "${copy}" ] || continue
    lock="${copy}.lock"
    if ! is_tracked "${lock}" || [ ! -f "${lock}" ]; then
      fail "${copy}" 1 "${rule}" "no lock file: add ${lock} recording the commit and sha256 this copy was taken from"
      continue
    fi

    ok=1
    source="$(json_string source "${lock}")"
    path="$(json_string path "${lock}")"
    commit="$(json_string commit "${lock}")"
    sha="$(json_string sha256 "${lock}")"
    if [ "${source}" != "${CANONICAL_REPO}" ]; then
      fail "${lock}" "$(line_of source "${lock}")" "${rule}" "malformed lock: \"source\" must be \"${CANONICAL_REPO}\""
      ok=0
    fi
    if [ "${path}" != "${CANONICAL_PATH}" ]; then
      fail "${lock}" "$(line_of path "${lock}")" "${rule}" "malformed lock: \"path\" must be \"${CANONICAL_PATH}\""
      ok=0
    fi
    if ! printf '%s' "${commit}" | grep -Eq '^[0-9a-f]{40}$'; then
      fail "${lock}" "$(line_of commit "${lock}")" "${rule}" "malformed lock: \"commit\" must be a 40-character commit sha"
      ok=0
    fi
    if ! printf '%s' "${sha}" | grep -Eq '^[0-9a-f]{64}$'; then
      fail "${lock}" "$(line_of sha256 "${lock}")" "${rule}" "malformed lock: \"sha256\" must be 64 hex digits"
      ok=0
    fi
    [ "${ok}" -eq 1 ] || continue

    actual="$(sha256_of "${copy}")"
    if [ "${actual}" != "${sha}" ]; then
      fail "${copy}" 1 "${rule}" "the copy's sha256 ${actual} differs from the lock's ${sha}: the copy was edited, or the lock is stale"
    fi

    # Trust the commit only if it is on the canonical default branch.
    if [ ! -f "${tmp}/reach-${commit}.txt" ]; then
      commit_on_default_branch "${commit}" >"${tmp}/reach-${commit}.txt"
    fi
    reach="$(cat "${tmp}/reach-${commit}.txt")"
    case "${reach}" in
      yes\ *) ;;
      no\ *)
        fail "${lock}" "$(line_of commit "${lock}")" "${rule}" "commit ${commit} is not on the default branch (${reach#no }) of ${CANONICAL_REPO}: it belongs to an unmerged branch or a fork. A lock must record a commit that has been merged there"
        continue
        ;;
      *)
        fail "${lock}" "$(line_of commit "${lock}")" "${rule}" "cannot verify that commit ${commit} is on the default branch of ${CANONICAL_REPO}: ${reach#unknown }"
        continue
        ;;
    esac

    canon="${tmp}/canonical-${commit}.css"
    if [ ! -f "${canon}" ]; then
      if ! fetch_canonical "${commit}" "${canon}"; then
        rm -f "${canon}"
        fail "${lock}" "$(line_of commit "${lock}")" "${rule}" "cannot read ${CANONICAL_PATH} from ${CANONICAL_REPO} at commit ${commit}"
        continue
      fi
    fi
    if ! cmp -s "${copy}" "${canon}"; then
      fail "${copy}" 1 "${rule}" "the copy differs from ${CANONICAL_PATH} in ${CANONICAL_REPO} at commit ${commit}"
    fi
  done
}

# ---- 2. hex-color ------------------------------------------------------------

write_hex_awk() {
  cat >"${tmp}/hex.awk" <<'AWK'
# Flags `#` + 3, 4, 6 or 8 hex digits where it is used as a color.
#
# A token is first cleared of the things that only look like a color whatever
# the file: a longer name, a URL fragment, a Markdown anchor, an HTML entity, a
# fragment attribute, url(#id). What is left is judged by where it stands:
#
#   css     a .css file or a <style> block. A color, unless it is in a comment
#           or reads as an id selector.
#   js      a script file, an Astro frontmatter or a <script> block. A color
#           only inside a string literal or a CSS declaration (a template
#           literal's line); never in a comment or as a private member.
#   markup  everything else: HTML, Astro templates, Markdown prose.
#
# A token of 3 or 4 decimal digits (#123, #1234) is also what an issue
# reference looks like. Outside css it is a color only where a color is
# plainly meant: in quotes, in a style attribute, after `=`, after a CSS
# property name such as `color:`, or after a CSS value such as `1px solid`.
# 6 and 8 digits are always a color.
function esc(s) {
  gsub(/%/, "%25", s); gsub(/,/, "%2C", s); gsub(/:/, "%3A", s)
  return s
}
function runlen(s, c,    n) {
  n = 0
  while (substr(s, n + 1, 1) == c) n++
  return n
}
# Position of the last occurrence of t in s, or 0.
function lastidx(s, t,    p, base, k) {
  p = 0; base = 0
  while ((k = index(substr(s, base + 1), t)) > 0) { p = base + k; base = p }
  return p
}
# After reading s, are we inside an open/close pair? carry is the state before.
function inside(s, carry, opener, closer,    o, c) {
  o = lastidx(s, opener); c = lastidx(s, closer)
  if (o == 0 && c == 0) return carry
  return (o > c) ? 1 : 0
}
# Where script text s ends: "code", "str" (in a string literal) or "comment".
# block says whether s starts inside a block comment; jsend says whether it
# ends inside one.
function jsstate(s, block,    i, n, ch, nx, q) {
  n = length(s); q = ""
  for (i = 1; i <= n; i++) {
    ch = substr(s, i, 1)
    if (block) {
      if (ch == "*" && substr(s, i + 1, 1) == "/") { block = 0; i++ }
      continue
    }
    if (q != "") {
      if (ch == "\\") i++
      else if (ch == q) q = ""
      continue
    }
    if (ch == "\"" || ch == "'" || ch == "`") { q = ch; continue }
    if (ch == "/") {
      nx = substr(s, i + 1, 1)
      if (nx == "/") { jsend = 0; return "comment" }
      if (nx == "*") { block = 1; i++ }
    }
  }
  jsend = block
  if (block) return "comment"
  return (q != "") ? "str" : "code"
}
FNR == 1 {
  fence = ""; flen = 0
  fname = FILENAME; sub(/^\.\//, "", fname)
  ext = fname; sub(/.*\./, "", ext); ext = tolower(ext)
  md = (ext == "md" || ext == "mdx")
  js = (ext == "ts" || ext == "tsx" || ext == "js" || ext == "jsx" || ext == "mjs")
  css = (ext == "css")
  astro = (ext == "astro")
  frontmatter = 0; instyle = 0; inscript = 0; csscomment = 0; jsblock = 0
}
md {
  # Fenced code blocks are examples, not styling: skip them.
  t = $0; sub(/^[ \t>]*/, "", t)
  c = substr(t, 1, 1)
  if (fence == "") {
    # CommonMark: a backtick fence has no backtick in its info string, so
    # ```inline``` code is a code span and opens nothing.
    if ((c == "`" || c == "~") && runlen(t, c) >= 3 &&
        !(c == "`" && index(substr(t, runlen(t, c) + 1), "`") > 0)) { fence = c; flen = runlen(t, c); next }
  } else {
    if (c == fence && runlen(t, c) >= flen) {
      rest = substr(t, runlen(t, c) + 1)
      if (rest ~ /^[ \t]*$/) { fence = ""; flen = 0 }
    }
    next
  }
}
# An Astro file opens with its script, between two --- lines.
astro && FNR == 1 && /^---[ \t]*$/ { frontmatter = 1; next }
astro && frontmatter && /^---[ \t]*$/ { frontmatter = 0; jsblock = 0; next }
{
  line = $0; off = 0
  while (match(line, /#[0-9a-fA-F]+/)) {
    start = off + RSTART
    n = RLENGTH - 1
    tok = substr(line, RSTART, RLENGTH)
    before = substr($0, 1, start - 1)
    after = substr($0, start + RLENGTH)
    line = substr(line, RSTART + RLENGTH)
    off = start + RLENGTH - 1

    if (n != 3 && n != 4 && n != 6 && n != 8) continue
    # Part of a longer name: #header, #fab-button, #abcdefg.
    if (after ~ /^[A-Za-z0-9_-]/) continue

    prev = substr(before, length(before), 1)
    lb = tolower(before)

    # URL fragment (page#abc, /path/#abc), owner/repo#123, HTML entity (&#123;),
    # private field access (this.#abc), a second # (##abc).
    if (prev ~ /[A-Za-z0-9_&\/.#]/) continue
    # Markdown link to a heading anchor: [text](#abc).
    if (before ~ /\]\($/) continue
    # Heading id: ## Title {#abc}.
    if (prev == "{" && after ~ /^}/) continue
    # Unquoted fragment attribute: href=#abc.
    if (lb ~ /(href|link|url)=$/) continue
    # Reference to an element by id: url(#abc), url("#abc").
    if (lb ~ /url\([ \t]*["']?$/) continue

    quoted = (prev == "\"" || prev == "'" || prev == "`")
    if (quoted) {
      # A quoted fragment or selector, not a color: href="#abc",
      # href={"#abc"}, link: '#abc', querySelector('#abc').
      pre = substr(lb, 1, length(lb) - 1)
      if (pre ~ /(^|[^a-z0-9_])(href|link|slug|url|hash|anchor|selector)[ \t]*[=:]+[ \t]*[{(]?[ \t]*$/) continue
      if (pre ~ /(queryselector|queryselectorall|closest|matches|\$)\([ \t]*$/) continue
    }

    # 3 or 4 decimal digits: an issue reference unless a color is plainly meant.
    refshape = (tok ~ /^#[0-9]+$/ && n <= 4)
    property = (lb ~ /(color|background|fill|stroke|border|outline|shadow|accent)[a-z-]*[ \t]*:[ \t]*$/)
    styleattr = (lb ~ /style[ \t]*=[ \t]*"[^"]*$/ || lb ~ /style[ \t]*=[ \t]*'[^']*$/)
    # After a CSS value: `1px solid #333`, `0 0 4px #000`.
    value = (lb ~ /(solid|dashed|dotted|double|inset|[0-9.]+(px|em|rem|%))[ \t]+$/)

    if (js || frontmatter) where = "js"
    else if (css || inside(lb, instyle, "<style", "</style")) where = "css"
    else if (inside(lb, inscript, "<script", "</script")) where = "js"
    else where = "markup"

    if (where == "css") {
      # In a comment: /* fixes #142 */, /* was #34d3e8 */.
      if (inside(before, csscomment, "/*", "*/")) continue
      if (!quoted) {
        # CSS id selector: `#abc {`, `nav #abc a {`, or a line of a selector
        # list, `nav #abc a,`. The last form also matches one line of a
        # multi-line value list (`#fff 0%,`); the list's other lines, which
        # hold a `(`, `)` or `;`, are still reported.
        if (after ~ /\{[ \t]*$/) continue
        if (before !~ /[{};]/) {
          sel = after
          i = index(sel, "{")
          if (i > 0) {
            sel = substr(sel, 1, i - 1)
            if (sel !~ /[;}]/) continue
          } else if (before !~ /[:(]/ && after ~ /^[^;:(){}]*,[ \t]*$/) continue
        }
      }
    } else if (where == "js") {
      st = jsstate(before, jsblock)
      # In a comment: // see #123, /* #abc */.
      if (st == "comment") continue
      if (!quoted) {
        if (st == "str") {
          # Inside a longer string: '1px solid #fff' is a color, 'see #123'
          # is not.
          if (refshape && !property && !styleattr && !value) continue
        } else {
          # Outside a string a script has no colors: `#abc = 1;` and
          # `class A { #abc = 1; }` are private members. The exception is a
          # line of CSS in a template literal: `color: #fff;`.
          if (lb !~ /(^|[;{ \t])[a-z-]+[ \t]*:[ \t]*[^;{}:]*$/) continue
        }
      }
    } else {
      if (!quoted && prev != "=" && !styleattr && refshape && !property && !value) continue
    }

    printf "::error file=%s,line=%d::hex-color: hard-coded hex color %s; use a CSS custom property from mif-brand.css\n", esc(fname), FNR, tok
  }

  # Carry the block state to the next line.
  low = tolower($0)
  if (js || frontmatter) {
    jsstate($0, jsblock); jsblock = jsend
  } else {
    wasstyle = (css || instyle)
    instyle = inside(low, instyle, "<style", "</style")
    inscript = inside(low, inscript, "<script", "</script")
    if (css || instyle) csscomment = inside($0, (wasstyle ? csscomment : 0), "/*", "*/")
    else csscomment = 0
    if (inscript) { jsstate($0, jsblock); jsblock = jsend } else jsblock = 0
  }
}
AWK
}

check_hex_color() {
  grep -E '^(site/)?src/' "${tmp}/files" |
    grep -Ei '\.(astro|css|md|mdx|ts|tsx|js|jsx|mjs|html)$' |
    grep -Ev '(^|/)(dist|node_modules)/' |
    grep -Ev '(^|/)(mif-brand\.css|tokens\.json)$' |
    existing >"${tmp}/hex-files" || true
  write_hex_awk
  awk_over "${tmp}/hex-files" -f "${tmp}/hex.awk"
}

# ---- 3. banned-word ----------------------------------------------------------

write_banned_awk() {
  cat >"${tmp}/banned.awk" <<'AWK'
function esc(s) {
  gsub(/%/, "%25", s); gsub(/,/, "%2C", s); gsub(/:/, "%3A", s)
  return s
}
function runlen(s, c,    n) {
  n = 0
  while (substr(s, n + 1, 1) == c) n++
  return n
}
# The first file is the word list: one term per line, # comments allowed.
FILENAME == words {
  t = $0; sub(/\r$/, "", t); sub(/^[ \t]+/, "", t); sub(/[ \t]+$/, "", t)
  if (t != "" && t !~ /^#/) { nterms++; shown[nterms] = t; term[nterms] = tolower(t) }
  next
}
FNR == 1 { fence = ""; flen = 0; fname = FILENAME; sub(/^\.\//, "", fname) }
{
  t = $0; sub(/^[ \t>]*/, "", t)
  c = substr(t, 1, 1)
  if (fence == "") {
    # CommonMark: a backtick fence has no backtick in its info string, so
    # ```inline``` code is a code span and opens nothing.
    if ((c == "`" || c == "~") && runlen(t, c) >= 3 &&
        !(c == "`" && index(substr(t, runlen(t, c) + 1), "`") > 0)) { fence = c; flen = runlen(t, c); next }
  } else {
    if (c == fence && runlen(t, c) >= flen) {
      rest = substr(t, runlen(t, c) + 1)
      if (rest ~ /^[ \t]*$/) { fence = ""; flen = 0 }
    }
    next
  }
  low = tolower($0)
  for (k = 1; k <= nterms; k++) {
    s = low; base = 0
    while ((i = index(s, term[k])) > 0) {
      pos = base + i
      b = (pos > 1) ? substr(low, pos - 1, 1) : ""
      a = substr(low, pos + length(term[k]), 1)
      # Whole phrase only: not inside a longer word.
      if (b !~ /[a-z0-9]/ && a !~ /[a-z0-9]/) {
        printf "::error file=%s,line=%d::banned-word: banned word \"%s\"; say what the thing does instead\n", esc(fname), FNR, shown[k]
        break
      }
      s = substr(s, i + length(term[k])); base = pos + length(term[k]) - 1
    }
  }
}
AWK
}

check_banned_word() {
  [ -f "${banned_words}" ] || die "banned-word list not found: ${banned_words}"
  grep -E '^(README\.md$|docs/|src/content/|site/src/content/)' "${tmp}/files" |
    grep -Ei '\.(md|mdx)$' |
    grep -Ev '^(\.github/skills|brand)/' |
    grep -Evi '(^|/)style-guide\.mdx?$' |
    grep -Ev '(^|/)(dist|node_modules)/' |
    existing >"${tmp}/banned-files" || true
  [ -s "${tmp}/banned-files" ] || return 0
  write_banned_awk
  sed 's|^|./|' "${tmp}/banned-files" | tr '\n' '\0' |
    xargs -0 awk -v words="${banned_words}" -f "${tmp}/banned.awk" "${banned_words}" >>"${findings}" ||
    die "awk failed while scanning files"
}

# ---- 4. adr-location ---------------------------------------------------------

check_adr_location() {
  local rule="adr-location" f
  # Not decision records: build output, test data, eval data, and a skill
  # that happens to be named `adr` (skills/adr/SKILL.md).
  local ignored='(^|/)(node_modules|dist|fixtures?|__fixtures__|testdata|test-data|test_data|tests?|__tests__|evals?|skills)/'

  # Misnamed files in docs/adr.
  while IFS= read -r f; do
    [ -n "${f}" ] || continue
    fail "${f}" 1 "${rule}" "file name does not match ADR-NNN-kebab-title.md (only README.md may sit beside the records)"
  done < <(grep -E '^docs/adr/' "${tmp}/files" |
    grep -Ev '^docs/adr/(README\.md|ADR-[0-9]{3}-[a-z0-9]+(-[a-z0-9]+)*\.md)$' || true)

  # Decision-record folders anywhere else: a folder named adr, adrs or
  # decisions that holds Markdown. A folder of that name holding only code
  # (src/decisions/engine.ts) is not a set of records. One finding per folder,
  # on its first tracked Markdown file.
  grep -Ev "${ignored}" "${tmp}/files" | grep -Ev '^docs/adr/' |
    grep -Ei '\.(md|mdx)$' |
    awk -F/ '
      function esc(s) { gsub(/%/, "%25", s); gsub(/,/, "%2C", s); gsub(/:/, "%3A", s); return s }
      {
        dir = ""
        for (i = 1; i < NF; i++) {
          dir = dir (i > 1 ? "/" : "") $i
          name = tolower($i)
          if (name == "adr" || name == "adrs" || name == "decisions") {
            if (!(dir in seen)) {
              seen[dir] = 1
              printf "::error file=%s,line=1::adr-location: decision records in %s/ belong in docs/adr/\n", esc($0), dir
            }
            break
          }
        }
      }' >>"${findings}" || true
}

# ---- 5. docs-folders ---------------------------------------------------------

check_docs_folders() {
  grep -Ev '(^|/)(node_modules|dist)/' "${tmp}/files" |
    awk -F/ '
      function esc(s) { gsub(/%/, "%25", s); gsub(/,/, "%2C", s); gsub(/:/, "%3A", s); return s }
      BEGIN {
        wrong["tutorial"] = "tutorials"; wrong["how-tos"] = "how-to"; wrong["howto"] = "how-to"
        wrong["guides"] = "how-to"; wrong["concepts"] = "explanation"; wrong["explanations"] = "explanation"
        right["tutorials"] = 1; right["how-to"] = 1; right["reference"] = 1; right["explanation"] = 1
      }
      {
        # The folder directly under a docs root, when the file is inside one.
        if ($1 == "docs" && NF >= 3) { root = "docs"; child = $2 }
        else if ($1 == "src" && $2 == "content" && $3 == "docs" && NF >= 5) { root = "src/content/docs"; child = $4 }
        else if ($1 == "site" && $2 == "src" && $3 == "content" && $4 == "docs" && NF >= 6) { root = "site/src/content/docs"; child = $5 }
        else next
        dir = root "/" child
        if (!(dir in first)) { first[dir] = $0; order[++n] = dir; name[dir] = child; real[dir] = 0 }
        base = $NF
        if (base != ".gitkeep" && base != ".keep" && base != ".gitignore") real[dir]++
      }
      END {
        for (i = 1; i <= n; i++) {
          dir = order[i]; c = name[dir]
          if (c in wrong)
            printf "::error file=%s,line=1::docs-folders: folder %s/ must be named %s (the Diataxis folders are tutorials, how-to, reference, explanation)\n", esc(first[dir]), dir, wrong[c]
          else if ((c in right) && real[dir] == 0)
            printf "::error file=%s,line=1::docs-folders: folder %s/ is empty; create a Diataxis folder when its first document exists\n", esc(first[dir]), dir
        }
      }' >>"${findings}" || true
}

# ---- 6. required-files -------------------------------------------------------

check_required_files() {
  local rule="required-files" f found
  for f in README.md CONTRIBUTING.md SECURITY.md LICENSE CHANGELOG.md .editorconfig; do
    is_tracked "${f}" || fail "${f}" 1 "${rule}" "required file ${f} is missing"
  done
  found=0
  for f in .markdownlint.json .markdownlint.jsonc .markdownlint.yaml .markdownlint-cli2.jsonc .markdownlint-cli2.yaml; do
    if is_tracked "${f}"; then found=1; fi
  done
  if [ "${found}" -eq 0 ]; then
    fail ".markdownlint-cli2.jsonc" 1 "${rule}" "no markdownlint configuration (.markdownlint.json, .markdownlint.jsonc, .markdownlint.yaml, .markdownlint-cli2.jsonc or .markdownlint-cli2.yaml)"
  fi
}

# ---- run ---------------------------------------------------------------------

for rule in ${only}; do
  case "${rule}" in
    brand-css-copy) check_brand_css_copy ;;
    hex-color) check_hex_color ;;
    banned-word) check_banned_word ;;
    adr-location) check_adr_location ;;
    docs-folders) check_docs_folders ;;
    required-files) check_required_files ;;
  esac
done

if [ -s "${findings}" ]; then
  cat "${findings}"
  total="$(wc -l <"${findings}" | tr -d ' ')"
  echo "style-gate: ${total} failure(s)"
  sed -n 's/^::error [^:]*::\([a-z-]*\): .*/\1/p' "${findings}" | sort | uniq -c |
    awk '{printf "  %s: %d\n", $2, $1}'
  exit 1
fi
echo "style-gate: passed ($(echo "${only}" | xargs))"
