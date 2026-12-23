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
#                    canonical file at the commit the lock records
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
#                              offline runs: the lock's commit is not fetched.
#   STYLE_GATE_CANONICAL_GIT   a local clone of the canonical repository; the
#                              file is read with `git show <commit>:<path>`.
#   GH_TOKEN / GITHUB_TOKEN    used, when set, to fetch the canonical file
#                              through the GitHub API. Without one the file is
#                              fetched from raw.githubusercontent.com.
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
  sed 's|^|./|' "${list}" | tr '\n' '\0' | xargs -0 awk "$@" >>"${findings}"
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

# fetch_canonical <commit> <dest>: write the canonical stylesheet at a commit.
fetch_canonical() {
  local commit="$1" dest="$2" token
  if [ -n "${canonical_file}" ]; then
    [ -f "${canonical_file}" ] || return 1
    cp "${canonical_file}" "${dest}"
    return 0
  fi
  if [ -n "${canonical_git}" ]; then
    git -C "${canonical_git}" show "${commit}:${CANONICAL_PATH}" >"${dest}" 2>/dev/null
    return $?
  fi
  token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
  if [ -n "${token}" ]; then
    curl -fsSL --retry 3 \
      -H "Authorization: Bearer ${token}" \
      -H "Accept: application/vnd.github.raw+json" \
      -H "X-GitHub-Api-Version: 2022-11-28" \
      -o "${dest}" \
      "https://api.github.com/repos/${CANONICAL_REPO}/contents/${CANONICAL_PATH}?ref=${commit}"
    return $?
  fi
  curl -fsSL --retry 3 -o "${dest}" \
    "https://raw.githubusercontent.com/${CANONICAL_REPO}/${commit}/${CANONICAL_PATH}"
}

check_brand_css_copy() {
  local rule="brand-css-copy" copy lock source path commit sha actual canon ok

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
# Flags `#` + 3, 4, 6 or 8 hex digits where it is used as a color. Everything
# below the token scan is about telling a color from the other things that
# look like one: URL fragments, Markdown anchors, issue references, HTML
# entities, CSS id selectors and JavaScript private fields.
function esc(s) {
  gsub(/%/, "%25", s); gsub(/,/, "%2C", s); gsub(/:/, "%3A", s)
  return s
}
function runlen(s, c,    n) {
  n = 0
  while (substr(s, n + 1, 1) == c) n++
  return n
}
FNR == 1 {
  fence = ""; flen = 0
  fname = FILENAME; sub(/^\.\//, "", fname)
  ext = fname; sub(/.*\./, "", ext); ext = tolower(ext)
  md = (ext == "md" || ext == "mdx")
  js = (ext == "ts" || ext == "tsx" || ext == "js" || ext == "jsx" || ext == "mjs")
}
md {
  # Fenced code blocks are examples, not styling: skip them.
  t = $0; sub(/^[ \t>]*/, "", t)
  c = substr(t, 1, 1)
  if (fence == "") {
    if ((c == "`" || c == "~") && runlen(t, c) >= 3) { fence = c; flen = runlen(t, c); next }
  } else {
    if (c == fence && runlen(t, c) >= flen) {
      rest = substr(t, runlen(t, c) + 1)
      if (rest ~ /^[ \t]*$/) { fence = ""; flen = 0 }
    }
    next
  }
}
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

    if (prev == "\"" || prev == "'" || prev == "`") {
      # A quoted fragment or selector, not a color: href="#abc",
      # link: '#abc', querySelector('#abc').
      pre = substr(lb, 1, length(lb) - 1)
      if (pre ~ /(^|[^a-z0-9_])(href|link|slug|url|hash|anchor|selector)[ \t]*[=:]+[ \t]*$/) continue
      if (pre ~ /(queryselector|queryselectorall|closest|matches|\$)\([ \t]*$/) continue
    } else {
      # Issue or pull request reference in prose: #123, #1234.
      if (md && tok ~ /^#[0-9]+$/ &&
          lb !~ /(color|background|fill|stroke|border|outline|shadow|accent)[a-z-]*[ \t]*:[ \t]*$/) continue

      if (js) {
        # Private class member: `#abc = 1;`, `static #abc() {`.
        m = before
        gsub(/(static|get|set|async|readonly|private|public|protected|declare|accessor|override)[ \t]+/, "", m)
        if (m ~ /^[ \t]*$/) continue
      } else {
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
    }

    printf "::error file=%s,line=%d::hex-color: hard-coded hex color %s; use a CSS custom property from mif-brand.css\n", esc(fname), FNR, tok
  }
}
AWK
}

check_hex_color() {
  grep -E '^(site/)?src/' "${tmp}/files" |
    grep -Ei '\.(astro|css|md|mdx|ts|tsx|js|jsx|mjs|html)$' |
    grep -Ev '(^|/)(dist|node_modules|brand)/' |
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
    if ((c == "`" || c == "~") && runlen(t, c) >= 3) { fence = c; flen = runlen(t, c); next }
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
    xargs -0 awk -v words="${banned_words}" -f "${tmp}/banned.awk" "${banned_words}" >>"${findings}"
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

  # Decision-record folders anywhere else. One finding per folder, on its
  # first tracked file.
  grep -Ev "${ignored}" "${tmp}/files" | grep -Ev '^docs/adr/' |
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
