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
#                    (in Markdown, fenced code and a code span that opens and
#                    closes on one line are data and are not read; a span
#                    never crosses a line, so a value in a span that wraps is
#                    reported)
#   banned-word      no banned word in README.md or docs prose
#   adr-location     decision records live at docs/adr/ADR-NNN-kebab-title.md
#   docs-folders     the Diataxis folders are named tutorials, how-to,
#                    reference, explanation, and none is empty; a tracked
#                    link to a folder is judged by its name, as a folder is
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
#   GITHUB_REPOSITORY          in CI, the repository being checked
#                              (owner/name). It decides whether a stated
#                              exception (see EXCEPTIONS below) applies.
#   STYLE_GATE_REPOSITORY      for tests and local runs: the repository to
#                              check as. Ignored when GITHUB_ACTIONS is `true`.
#
# Which repository is being checked: GITHUB_REPOSITORY in CI; otherwise
# STYLE_GATE_REPOSITORY, then GITHUB_REPOSITORY, then the `origin` remote URL
# when it is a github.com address (https, ssh, or an ssh host alias such as
# `github.com-work:`). When none of these gives a name, the repository is
# unknown and no exception applies.
#
# The reusable workflow sets none of the three STYLE_GATE_CANONICAL_* hooks: in
# CI a lock's commit is always checked against the real default branch.
#
# What hex-color reads in a Markdown or MDX page:
#   - A fenced block is not read. A fence may open on a list-marker line
#     (`- ```css`), and its closing line may end with a carriage return.
#   - A code span is read on one line: a run of backticks, closed by the next
#     run of exactly that length on the same line. A value inside it is data.
#     A run with no partner on its line is plain text. A span never crosses a
#     line, so a value in a span that wraps is reported.
#   - A tag named inside such a span, `<style>`, opens no style or script
#     block. A <style or <script tag opens one only when the name is whole
#     (<StyleSwatch is another element) and the tag does not end with `/>` on
#     its line.
#   - A quoted style attribute is looked for in the line as written: a hex
#     value in style="..." is reported, between backticks or not.
#   - In MDX, a backtick pair opened inside a JSX expression, `{` ... `}`, is
#     a template literal and its value is reported. The expression is followed
#     across lines, up to the next blank line.
# Not read, so not reported:
#   - a backslash before a backtick: \` opens and closes a span like any
#     other backtick
#   - a value in an attribute other than style that stands between two
#     backticks of its line, as in title="`" fill="#1f2937" alt="`"
#   - a JSX expression that runs across a blank line
#   - in Markdown prose after a tag named in a code span: a token of 3 or 4
#     decimal digits (#123) with no CSS property before it. It is read as an
#     issue reference, as anywhere else in prose.
#
# Dependencies: bash (3.2 or later), git, grep, sed, awk, curl, and sha256sum
# or shasum. The awk programs use no interval expressions, so they run under
# mawk, gawk and BSD awk alike. Everything runs with LC_ALL=C.

set -euo pipefail

# Every tool here reads bytes, not characters. In a UTF-8 locale BSD awk stops
# with `towc: multibyte conversion failure` when a match ends beside a
# multibyte character (an en dash before `#144`), and BSD sed stops on a byte
# sequence that is not valid UTF-8. Nothing below depends on the locale: the
# patterns are ASCII, and other bytes are copied through as they are.
export LC_ALL=C

readonly CANONICAL_REPO="modeled-information-format/.github"
readonly CANONICAL_PATH="brand/mif-brand.css"
readonly ALL_RULES="brand-css-copy hex-color banned-word adr-location docs-folders required-files"

# Stated exceptions (STYLE-GUIDE.md). One per line: rule id, repository, path
# prefix. In that repository, that rule does not read the files under that
# prefix. The list lives here, in the canonical repository, and nowhere else:
# no file in the repository being checked can add to it.
#
#   mif-rs keeps docs/references/errors/: it is the published address of its
#   RFC 9457 problem types, live and compiled into released binaries.
readonly EXCEPTIONS="docs-folders modeled-information-format/mif-rs docs/references/errors/"

# Stated exceptions for a link's name. One per line: rule id, repository, the
# tracked link, the folder it leads to. In that repository, that rule does not
# judge the name of that one link, and only while it leads to that folder.
#
#   mif-rs publishes docs/references/ through site/src/content/docs/references:
#   that is how docs/references/errors/ is served at the address above. Any
#   other file under docs/references/ still fails, by the folder's own name.
readonly LINK_EXCEPTIONS="docs-folders modeled-information-format/mif-rs site/src/content/docs/references docs/references"

# The names docs-folders refuses, each with the name it must be. The second
# list is for a link only: a folder of decision records under another name is
# adr-location's finding, but a link to docs/adr named `decisions` is one
# tracked entry that rule does not read, and it publishes the wrong address.
readonly WRONG_FOLDER_NAMES="tutorial:tutorials how-tos:how-to howto:how-to guides:how-to concepts:explanation explanations:explanation references:reference"
readonly WRONG_LINK_NAMES="${WRONG_FOLDER_NAMES} decisions:adr adrs:adr"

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
# The tracked entries that are symbolic links (index mode 120000). The gate
# never opens one of these by its name: see resolve_tracked_link.
git -c core.quotePath=false ls-files -s |
  awk -F'\t' '{ split($1, m, " "); if (m[1] == "120000") print $2 }' >"${tmp}/links"
findings="${tmp}/findings"
: >"${findings}"
: >"${tmp}/file-link-errors"
: >"${tmp}/file-link-reported"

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

is_link() {
  grep -Fxq -- "$1" "${tmp}/links"
}

# normalize_path: read a path on stdin and print it with `.`, `..` and empty
# parts worked out, by its text alone. Prints `//outside` when it climbs above
# the folder the gate is run in.
normalize_path() {
  awk -F/ '
    {
      n = 0
      for (i = 1; i <= NF; i++) {
        if ($i == "" || $i == ".") continue
        if ($i == "..") { if (n == 0) { print "//outside"; exit } n--; continue }
        part[++n] = $i
      }
      out = ""
      for (i = 1; i <= n; i++) out = out (i > 1 ? "/" : "") part[i]
      print out
    }'
}

# link_text <tracked link>: the text of the link, read from the index. The
# path is relative to the folder the gate is run in (`:./`), as the file list
# is.
link_text() {
  git cat-file blob ":./$1" 2>/dev/null
}

# resolve_link_path <path>: a tracked symbolic link is never opened by its
# name, because the operating system would follow it wherever it leads, out of
# the repository included. Where it leads is worked out here from the link
# text in the index, link after link, by text alone. Sets:
#
#   link_path    the path inside the repository that the path leads to, with
#                no link left in it; or nothing
#   link_error   why the link is refused, when link_path is empty
#
# Refused: a target that is absolute, climbs out of the repository, is the
# repository root, or runs through more than 16 links (a loop).
resolve_link_path() {
  local path="$1" hops=0 prefix rest text next
  link_path=""
  link_error=""
  while :; do
    # The shortest leading part of the path that is itself a tracked link.
    prefix=""
    rest="${path}"
    next=""
    while :; do
      next="${next:+${next}/}${rest%%/*}"
      if is_link "${next}"; then prefix="${next}"; fi
      case "${rest}" in
        */*) rest="${rest#*/}" ;;
        *) rest=""; break ;;
      esac
      [ -z "${prefix}" ] || break
    done
    if [ -z "${prefix}" ]; then
      link_path="${path}"
      return 0
    fi
    hops=$((hops + 1))
    if [ "${hops}" -gt 16 ]; then
      link_error="runs through more than 16 links (a loop); point it at the file or folder itself"
      return 0
    fi
    if ! text="$(link_text "${prefix}")" || [ -z "${text}" ]; then
      link_error="cannot be read from the index (at ${prefix})"
      return 0
    fi
    case "${text}" in
      /*)
        link_error="points outside the repository (to the absolute path ${text}); the gate does not open it"
        return 0
        ;;
    esac
    next="$(printf '%s/%s/%s\n' "$(dirname "${prefix}")" "${text}" "${rest}" | normalize_path)"
    if [ "${next}" = "//outside" ]; then
      link_error="points outside the repository (to ${text}); the gate does not open it"
      return 0
    fi
    if [ -z "${next}" ]; then
      link_error="points at the repository root (${text}), not at a file or a folder of pages"
      return 0
    fi
    path="${next}"
  done
}

# has_tracked_files <folder>: does the folder hold a tracked file?
has_tracked_files() {
  awk -v root="$1/" 'index($0, root) == 1 { found = 1; exit } END { exit !found }' "${tmp}/files"
}

# resolve_tracked_link <path>: for a tracked file that is a link. Sets
# link_target to the tracked regular file it leads to, or link_error.
resolve_tracked_link() {
  link_target=""
  resolve_link_path "$1"
  [ -n "${link_path}" ] || return 0
  if is_tracked "${link_path}"; then
    link_target="${link_path}"
  else
    link_error="leads to ${link_path}, which is not a tracked file of this repository"
  fi
}

# real_file <rule-id> <tracked path>: set `real` to the path to open for a
# tracked file: the path itself, or for a link the tracked file it leads to.
# Returns 1, after reporting it once per run, when a link is refused.
real_file() {
  real="$2"
  is_link "$2" || return 0
  resolve_tracked_link "$2"
  if [ -n "${link_target}" ]; then
    real="${link_target}"
    return 0
  fi
  real=""
  if ! grep -Fxq -- "$2" "${tmp}/file-link-reported"; then
    printf '%s\n' "$2" >>"${tmp}/file-link-reported"
    fail "$2" 1 "$1" "the link $2 ${link_error}"
  fi
  return 1
}

# readable <rule-id> <name>: read a list of tracked files on stdin and write
# ${tmp}/<name>-found: the files awk may open, one per line. A regular file
# stands as it is. A file that is a link is replaced by the tracked file it
# leads to, so nothing is opened through a link and a finding names the file
# that holds the text. A link that is refused is reported and left out. The
# caller filters and de-duplicates the list (two links may lead to one file).
readable() {
  local rule="$1" name="$2" f
  : >"${tmp}/${name}-found"
  while IFS= read -r f; do
    [ -n "${f}" ] || continue
    if is_link "${f}"; then
      real_file "${rule}" "${f}" || continue
      f="${real}"
    fi
    # Tracked as a regular file: opened only if the work tree agrees.
    if [ -f "${f}" ] && [ ! -L "${f}" ]; then printf '%s\n' "${f}" >>"${tmp}/${name}-found"; fi
  done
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
  local rule="brand-css-copy" copy lock copy_name lock_name source path commit sha actual canon ok reach
  default_branch=""

  # The canonical repository holds the file itself, not a copy of it.
  if is_tracked "brand/style-gate.sh" || [ "${GITHUB_REPOSITORY:-}" = "${CANONICAL_REPO}" ]; then
    if ! is_tracked "${CANONICAL_PATH}"; then
      fail "${CANONICAL_PATH}" 1 "${rule}" "the canonical stylesheet ${CANONICAL_PATH} is missing"
    fi
  fi

  for copy in src/styles/mif-brand.css site/src/styles/mif-brand.css; do
    is_tracked "${copy}" || continue
    # A copy or a lock that is a link is read from the tracked file it leads
    # to; findings still name the link.
    copy_name="${copy}"
    lock_name="${copy}.lock"
    real_file "${rule}" "${copy_name}" || continue
    copy="${real}"
    [ -f "${copy}" ] || continue
    if ! is_tracked "${lock_name}"; then
      fail "${copy_name}" 1 "${rule}" "no lock file: add ${lock_name} recording the commit and sha256 this copy was taken from"
      continue
    fi
    real_file "${rule}" "${lock_name}" || continue
    lock="${real}"
    if [ ! -f "${lock}" ]; then
      fail "${copy_name}" 1 "${rule}" "no lock file: add ${lock_name} recording the commit and sha256 this copy was taken from"
      continue
    fi

    ok=1
    source="$(json_string source "${lock}")"
    path="$(json_string path "${lock}")"
    commit="$(json_string commit "${lock}")"
    sha="$(json_string sha256 "${lock}")"
    if [ "${source}" != "${CANONICAL_REPO}" ]; then
      fail "${lock_name}" "$(line_of source "${lock}")" "${rule}" "malformed lock: \"source\" must be \"${CANONICAL_REPO}\""
      ok=0
    fi
    if [ "${path}" != "${CANONICAL_PATH}" ]; then
      fail "${lock_name}" "$(line_of path "${lock}")" "${rule}" "malformed lock: \"path\" must be \"${CANONICAL_PATH}\""
      ok=0
    fi
    if ! printf '%s' "${commit}" | grep -Eq '^[0-9a-f]{40}$'; then
      fail "${lock_name}" "$(line_of commit "${lock}")" "${rule}" "malformed lock: \"commit\" must be a 40-character commit sha"
      ok=0
    fi
    if ! printf '%s' "${sha}" | grep -Eq '^[0-9a-f]{64}$'; then
      fail "${lock_name}" "$(line_of sha256 "${lock}")" "${rule}" "malformed lock: \"sha256\" must be 64 hex digits"
      ok=0
    fi
    [ "${ok}" -eq 1 ] || continue

    actual="$(sha256_of "${copy}")"
    if [ "${actual}" != "${sha}" ]; then
      fail "${copy_name}" 1 "${rule}" "the copy's sha256 ${actual} differs from the lock's ${sha}: the copy was edited, or the lock is stale"
    fi

    # Trust the commit only if it is on the canonical default branch.
    if [ ! -f "${tmp}/reach-${commit}.txt" ]; then
      commit_on_default_branch "${commit}" >"${tmp}/reach-${commit}.txt"
    fi
    reach="$(cat "${tmp}/reach-${commit}.txt")"
    case "${reach}" in
      yes\ *) ;;
      no\ *)
        fail "${lock_name}" "$(line_of commit "${lock}")" "${rule}" "commit ${commit} is not on the default branch (${reach#no }) of ${CANONICAL_REPO}: it belongs to an unmerged branch or a fork. A lock must record a commit that has been merged there"
        continue
        ;;
      *)
        fail "${lock_name}" "$(line_of commit "${lock}")" "${rule}" "cannot verify that commit ${commit} is on the default branch of ${CANONICAL_REPO}: ${reach#unknown }"
        continue
        ;;
    esac

    canon="${tmp}/canonical-${commit}.css"
    if [ ! -f "${canon}" ]; then
      if ! fetch_canonical "${commit}" "${canon}"; then
        rm -f "${canon}"
        fail "${lock_name}" "$(line_of commit "${lock}")" "${rule}" "cannot read ${CANONICAL_PATH} from ${CANONICAL_REPO} at commit ${commit}"
        continue
      fi
    fi
    if ! cmp -s "${copy}" "${canon}"; then
      fail "${copy_name}" 1 "${rule}" "the copy differs from ${CANONICAL_PATH} in ${CANONICAL_REPO} at commit ${commit}"
    fi
  done
}

# ---- which repository, and its stated exceptions -----------------------------

# repository_name: owner/name of the repository being checked, or nothing.
repository_name() {
  local url host rest
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    # In CI only the runner's own word counts; the test hook is not read.
    printf '%s' "${GITHUB_REPOSITORY:-}"
    return 0
  fi
  if [ -n "${STYLE_GATE_REPOSITORY:-}" ]; then
    printf '%s' "${STYLE_GATE_REPOSITORY}"
    return 0
  fi
  if [ -n "${GITHUB_REPOSITORY:-}" ]; then
    printf '%s' "${GITHUB_REPOSITORY}"
    return 0
  fi
  url="$(git config --get remote.origin.url 2>/dev/null || true)"
  url="${url%/}"
  url="${url%.git}"
  case "${url}" in
    https://*/*/*) rest="${url#https://}"; host="${rest%%/*}"; rest="${rest#*/}" ;;
    ssh://*/*/*) rest="${url#ssh://}"; host="${rest%%/*}"; rest="${rest#*/}" ;;
    *://*) return 0 ;;
    *:*/*) host="${url%%:*}"; rest="${url#*:}" ;;
    *) return 0 ;;
  esac
  host="${host##*@}"
  host="${host%%:*}"
  # github.com itself, or an ssh host alias of the form github.com-<name>.
  # Not github.com.example.org, and no other host.
  printf '%s' "${host}" | grep -Eq '^github\.com(-[A-Za-z0-9_-]+)?$' || return 0
  # Exactly owner/name.
  printf '%s' "${rest}" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' || return 0
  printf '%s' "${rest}"
}

# without_exceptions <rule-id>: copy the file list from stdin to stdout, less
# the files a stated exception covers for this rule in this repository.
without_exceptions() {
  local rule="$1" repo e_rule e_repo e_prefix list="${tmp}/excepted-$1"
  cat >"${list}"
  repo="$(repository_name)"
  if [ -n "${repo}" ]; then
    while read -r e_rule e_repo e_prefix; do
      [ "${e_rule}" = "${rule}" ] && [ "${e_repo}" = "${repo}" ] || continue
      awk -v prefix="${e_prefix}" 'index($0, prefix) != 1' "${list}" >"${list}.next"
      mv "${list}.next" "${list}"
    done <<EOF
${EXCEPTIONS}
EOF
  fi
  cat "${list}"
}

# link_excepted <rule-id> <link> <folder it leads to>: does a stated exception
# cover this link's name, for this rule in this repository?
link_excepted() {
  local repo e_rule e_repo e_link e_target
  repo="$(repository_name)"
  [ -n "${repo}" ] || return 1
  while read -r e_rule e_repo e_link e_target; do
    if [ "${e_rule}" = "$1" ] && [ "${e_repo}" = "${repo}" ] &&
      [ "${e_link}" = "$2" ] && [ "${e_target}" = "$3" ]; then
      return 0
    fi
  done <<EOF
${LINK_EXCEPTIONS}
EOF
  return 1
}

# ---- site content behind a link ----------------------------------------------

# Several sites keep their pages in docs/ and track `src/content/docs` (or
# `site/src/content/docs`) as a symbolic link to it. git lists such a link as
# one entry, so the pages are not under src/ in the file list. This resolves
# each tracked link, inside the repository only, to the folder it names:
#
#   ${tmp}/content-roots     one resolved folder per line
#   ${tmp}/link-errors       `<link><TAB><message>` for a link that is refused
#
# A site may also track folder links inside its content folder, at any depth,
# such as `site/src/content/docs/adr -> ../../../../docs/adr`. Each of those
# is resolved the same way, and so are the links inside the folders they lead
# to:
#
#   ${tmp}/content-folders   one resolved folder per line
#
# The difference: a content root is a docs root for the docs-folders rule; a
# content folder is only read for its files. A link inside the content folder
# that leads to a tracked file is left to `readable`.
#
# A link is refused when its target is absolute, climbs out of the repository,
# is the repository root, passes through another tracked link, or holds no
# tracked file. The target is read from the index, not the work tree, and is
# resolved by its text alone: nothing outside the repository is ever opened.
resolve_content_links() {
  local link target resolved prefix bad tab folder
  [ ! -f "${tmp}/content-roots" ] || return 0
  tab="$(printf '\t')"
  : >"${tmp}/content-roots"
  : >"${tmp}/link-errors"
  for link in src/content/docs site/src/content/docs; do
    is_link "${link}" || continue
    # `:./`: relative to the folder the gate is run in, as the file list is.
    target="$(link_text "${link}")" || die "cannot read the link ${link} from the index"
    case "${target}" in
      /*)
        printf '%s%sthe link %s points outside the repository (to the absolute path %s); site content must be tracked in this repository\n' \
          "${link}" "${tab}" "${link}" "${target}" >>"${tmp}/link-errors"
        continue
        ;;
    esac
    resolved="$(printf '%s/%s\n' "$(dirname "${link}")" "${target}" | normalize_path)"
    if [ "${resolved}" = "//outside" ]; then
      printf '%s%sthe link %s points outside the repository (to %s); site content must be tracked in this repository\n' \
        "${link}" "${tab}" "${link}" "${target}" >>"${tmp}/link-errors"
      continue
    fi
    if [ -z "${resolved}" ]; then
      printf '%s%sthe link %s points at the repository root (%s), not at a folder of pages\n' \
        "${link}" "${tab}" "${link}" "${target}" >>"${tmp}/link-errors"
      continue
    fi
    # The folder, or a folder above it, is itself a link: where that leads is
    # not followed.
    bad=""
    prefix="${resolved}"
    while :; do
      if is_link "${prefix}"; then bad="${prefix}"; fi
      case "${prefix}" in
        */*) prefix="${prefix%/*}" ;;
        *) break ;;
      esac
    done
    if [ -n "${bad}" ]; then
      printf '%s%sthe link %s points through another link (%s); point it at the folder that holds the pages\n' \
        "${link}" "${tab}" "${link}" "${bad}" >>"${tmp}/link-errors"
      continue
    fi
    if ! awk -v root="${resolved}/" 'index($0, root) == 1 { found = 1; exit } END { exit !found }' "${tmp}/files"; then
      printf '%s%sthe link %s points at %s, which holds no tracked file\n' \
        "${link}" "${tab}" "${link}" "${resolved}" >>"${tmp}/link-errors"
      continue
    fi
    printf '%s\n' "${resolved}" >>"${tmp}/content-roots"
  done

  # The folder links inside the content folder. Each folder is searched once,
  # so links that lead back to a folder already searched end the walk.
  : >"${tmp}/content-folders"
  : >"${tmp}/content-searched"
  { printf '%s\n' src/content/docs site/src/content/docs; cat "${tmp}/content-roots"; } >"${tmp}/content-queue"
  while [ -s "${tmp}/content-queue" ]; do
    folder="$(head -n 1 "${tmp}/content-queue")"
    sed '1d' "${tmp}/content-queue" >"${tmp}/content-queue.next"
    mv "${tmp}/content-queue.next" "${tmp}/content-queue"
    if grep -Fxq -- "${folder}" "${tmp}/content-searched"; then continue; fi
    printf '%s\n' "${folder}" >>"${tmp}/content-searched"
    awk -v root="${folder}/" 'index($0, root) == 1' "${tmp}/links" >"${tmp}/content-inner"
    while IFS= read -r link; do
      [ -n "${link}" ] || continue
      resolve_link_path "${link}"
      if [ -z "${link_path}" ]; then
        printf '%s%sthe link %s %s\n' "${link}" "${tab}" "${link}" "${link_error}" >>"${tmp}/link-errors"
      elif is_tracked "${link_path}"; then
        : # a link to a file: read by the rule that lists it
      elif has_tracked_files "${link_path}"; then
        printf '%s\n' "${link_path}" >>"${tmp}/content-folders"
        printf '%s\n' "${link_path}" >>"${tmp}/content-queue"
      else
        printf '%s%sthe link %s leads to %s, which is not a tracked file or folder of this repository\n' \
          "${link}" "${tab}" "${link}" "${link_path}" >>"${tmp}/link-errors"
      fi
    done <"${tmp}/content-inner"
  done
}

# report_link_errors <rule-id>: report the refused links, once per run, under
# the first rule that needs them.
report_link_errors() {
  local link message
  [ ! -f "${tmp}/link-errors-reported" ] || return 0
  : >"${tmp}/link-errors-reported"
  while IFS="$(printf '\t')" read -r link message; do
    [ -n "${link}" ] || continue
    # One error per link, also when a rule lists the link as a file later.
    if grep -Fxq -- "${link}" "${tmp}/file-link-reported"; then continue; fi
    printf '%s\n' "${link}" >>"${tmp}/file-link-reported"
    fail "${link}" 1 "$1" "${message}"
  done <"${tmp}/link-errors"
}

# linked_files: the tracked files under the resolved folders, one per line. A
# file reached by two routes is listed under its one real path.
linked_files() {
  local root
  while IFS= read -r root; do
    [ -n "${root}" ] || continue
    awk -v root="${root}/" 'index($0, root) == 1' "${tmp}/files"
  done < <(cat "${tmp}/content-roots" "${tmp}/content-folders")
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
# 6 and 8 decimal digits are a color too, except right after a word that names
# a tracker item (`Discussion #151372`): tracker numbers reach six digits.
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
function inside(s, carry, startmark, endmark,    o, c) {
  o = lastidx(s, startmark); c = lastidx(s, endmark)
  if (o == 0 && c == 0) return carry
  return (o > c) ? 1 : 0
}
# Position of the last tag in s (lowercase) that starts with t, `<style` or
# `</style`, or 0. The name must end there: <styleswatch is another element.
# With selfclosed set, a tag that ends with `/>` on this line is passed over:
# <script src="x" /> opens nothing.
function lasttag(s, t, selfclosed,    p, base, k, rest, g) {
  p = 0; base = 0
  while ((k = index(substr(s, base + 1), t)) > 0) {
    base += k
    rest = substr(s, base + length(t))
    if (rest ~ /^[a-z0-9_:.-]/) continue
    if (selfclosed) {
      g = index(rest, ">")
      if (g > 1 && substr(rest, g - 1, 1) == "/") continue
    }
    p = base
  }
  return p
}
# After reading s (lowercase), is a <style> or <script> element open? name is
# "style" or "script"; carry is the state before.
function tagopen(s, carry, name,    o, c) {
  o = lasttag(s, "<" name, 1); c = lasttag(s, "</" name, 0)
  if (o == 0 && c == 0) return carry
  return (o > c) ? 1 : 0
}
# Length of the run of backticks that starts at character i of s.
function tickrun(s, i,    k) {
  k = 0
  while (substr(s, i + k, 1) == "`") k++
  return k
}
# readspans: the code spans of one Markdown line s, read left to right. A
# span opens with a run of backticks and closes at the next run of exactly
# that length on the same line. A run with no such partner on its line is
# plain text and opens nothing. A span never crosses a line.
#
# Span q runs from column ls[q] (its opening run) to le[q] (the end of its
# closing run); nls is how many there are. lj[q] is set, in MDX only, when the
# opening run stands inside a JSX expression, `{` ... `}`: that pair is a
# JavaScript template literal (color={`#34d3e8`}), code the page runs, not a
# code span. depth is how many JSX expressions are open where the line
# starts; jsxend is how many are open where it ends. A brace inside a code
# span opens nothing, and neither does an escaped one, \{.
function readspans(s, depth,    n, i, ch, k, j, r, at, p) {
  nls = 0; n = length(s); i = 1
  while (i <= n) {
    ch = substr(s, i, 1)
    if (ch != "`") {
      if (!mdx) {
        # Nothing but a backtick matters: go to the next one.
        p = index(substr(s, i), "`")
        if (p == 0) break
        i += p - 1
        continue
      }
      if (ch == "\\" && substr(s, i + 1, 1) ~ /[{}]/) { i += 2; continue }
      if (ch == "{") depth++
      else if (ch == "}" && depth > 0) depth--
      i++
      continue
    }
    k = tickrun(s, i)
    at = 0; j = i + k
    while (j <= n) {
      if (substr(s, j, 1) != "`") { j++; continue }
      r = tickrun(s, j)
      if (r == k) { at = j; break }
      j += r
    }
    if (at > 0) {
      nls++; ls[nls] = i; le[nls] = at + k - 1; lj[nls] = (depth > 0)
      i = at + k
    } else i += k
  }
  jsxend = depth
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
  fence = ""; flen = 0; infm = 0; jsxdepth = 0
  fname = FILENAME; sub(/^\.\//, "", fname)
  ext = fname; sub(/.*\./, "", ext); ext = tolower(ext)
  md = (ext == "md" || ext == "mdx")
  mdx = (ext == "mdx")
  js = (ext == "ts" || ext == "tsx" || ext == "js" || ext == "jsx" || ext == "mjs")
  css = (ext == "css")
  astro = (ext == "astro")
  frontmatter = 0; instyle = 0; inscript = 0; csscomment = 0; jsblock = 0
}
md {
  # Fenced code blocks are examples, not styling: skip them.
  t = $0; sub(/^[ \t>]*/, "", t)
  if (fence == "") {
    # A fence may open on the line of a list marker: `- ```css`.
    while (sub(/^([-*+]|[0-9]+[.)])[ \t]+/, "", t)) sub(/^[ \t>]*/, "", t)
    c = substr(t, 1, 1)
    # CommonMark: a backtick fence has no backtick in its info string, so
    # ```inline``` code is a code span and opens nothing.
    if ((c == "`" || c == "~") && runlen(t, c) >= 3 &&
        !(c == "`" && index(substr(t, runlen(t, c) + 1), "`") > 0)) { fence = c; flen = runlen(t, c); next }
  } else {
    c = substr(t, 1, 1)
    if (c == fence && runlen(t, c) >= flen) {
      rest = substr(t, runlen(t, c) + 1)
      # \r: the line of a file with CRLF line endings.
      if (rest ~ /^[ \t\r]*$/) { fence = ""; flen = 0 }
    }
    next
  }
  # YAML front matter: its braces are not JSX.
  if (FNR == 1 && $0 ~ /^---[ \t\r]*$/) infm = 1
  else if (infm && $0 ~ /^(---|\.\.\.)[ \t\r]*$/) infm = 0
}
# An Astro file opens with its script, between two --- lines.
astro && FNR == 1 && /^---[ \t]*$/ { frontmatter = 1; next }
astro && frontmatter && /^---[ \t]*$/ { frontmatter = 0; jsblock = 0; next }
{
  # low is the line in lowercase. mlow is the same with each code span of a
  # Markdown line blanked out: a tag named in a span, `<style>`, is text the
  # page shows, and opens no style or script block.
  low = tolower($0); mlow = low; nls = 0
  if (md) {
    # An MDX expression may cross lines, up to the next blank line.
    if ($0 ~ /^[ \t\r]*$/) jsxdepth = 0
    jsxend = jsxdepth
    if (index($0, "`") > 0 || (mdx && $0 ~ /[{}]/)) readspans($0, jsxdepth)
    if (nls > 0 && low ~ /<\/?(style|script)/) {
      for (q = 1; q <= nls; q++) {
        if (lj[q]) continue
        mlow = substr(mlow, 1, ls[q] - 1) sprintf("%" (le[q] - ls[q] + 1) "s", "") substr(mlow, le[q] + 1)
      }
    }
  }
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
    lb = substr(low, 1, start - 1)
    mb = substr(mlow, 1, start - 1)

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

    if (js || frontmatter) where = "js"
    else if (css || tagopen(mb, instyle, "style")) where = "css"
    else if (tagopen(mb, inscript, "script")) where = "js"
    else where = "markup"

    # Markdown prose: a value inside a code span of this line, `#34d3e8`, is
    # shown as data, not used as a color. A style attribute is never a code
    # span: it is looked for in the line as written, backticks or not. A
    # template literal inside a JSX expression of an MDX page is not a code
    # span either (span is 2 for that one).
    styleattr = (lb ~ /style[ \t]*=[ \t]*"[^"]*$/ || lb ~ /style[ \t]*=[ \t]*'[^']*$/)
    span = 0
    for (q = 1; q <= nls; q++) if (start > ls[q] && start <= le[q]) span = lj[q] ? 2 : 1
    if (md && where == "markup" && !styleattr && span == 1) continue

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
    # A longer all-decimal token right after a word that names a tracker item:
    # `Discussion #151372`, `fixes #100200`. Tracker numbers reach six digits.
    longref = (tok ~ /^#[0-9]+$/ && n > 4 &&
      lb ~ /(^|[^a-z])(issue|issues|discussion|discussions|pull request|pr|bug|ticket|fix|fixes|fixed|close|closes|closed|resolve|resolves|resolved|gh)[ \t]+$/)
    # After a CSS value: `1px solid #333`, `0 0 4px #000`.
    value = (lb ~ /(solid|dashed|dotted|double|inset|[0-9.]+(px|em|rem|%))[ \t]+$/)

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
          if ((refshape || longref) && !property && !styleattr && !value) continue
        } else {
          # Outside a string a script has no colors: `#abc = 1;` and
          # `class A { #abc = 1; }` are private members. The exception is a
          # line of CSS in a template literal: `color: #fff;`.
          if (lb !~ /(^|[;{ \t])[a-z-]+[ \t]*:[ \t]*[^;{}:]*$/) continue
        }
      }
    } else {
      if (!quoted && prev != "=" && !styleattr && (refshape || longref) && !property && !value) continue
    }

    printf "::error file=%s,line=%d::hex-color: hard-coded hex color %s; use a CSS custom property from mif-brand.css\n", esc(fname), FNR, tok
  }

  # Carry the block state to the next line.
  if (mdx) jsxdepth = (infm ? 0 : jsxend)
  if (js || frontmatter) {
    jsstate($0, jsblock); jsblock = jsend
  } else {
    wasstyle = (css || instyle)
    instyle = tagopen(mlow, instyle, "style")
    inscript = tagopen(mlow, inscript, "script")
    if (css || instyle) csscomment = inside($0, (wasstyle ? csscomment : 0), "/*", "*/")
    else csscomment = 0
    if (inscript) { jsstate($0, jsblock); jsblock = jsend } else jsblock = 0
  }
}
AWK
}

# The files of a list that hex-color reads.
hex_scope() {
  grep -Ei '\.(astro|css|md|mdx|ts|tsx|js|jsx|mjs|html)$' |
    grep -Ev '(^|/)(dist|node_modules)/' |
    grep -Ev '(^|/)(mif-brand\.css|tokens\.json)$' || true
}

check_hex_color() {
  resolve_content_links
  report_link_errors hex-color
  { grep -E '^(site/)?src/' "${tmp}/files" || true; linked_files; } | LC_ALL=C sort -u |
    hex_scope >"${tmp}/hex-list"
  readable hex-color hex <"${tmp}/hex-list"
  # Again after links are resolved: a link may lead to a file that is out of
  # scope, or to one that is already listed.
  hex_scope <"${tmp}/hex-found" | LC_ALL=C sort -u >"${tmp}/hex-files"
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

# The files of a list that banned-word reads.
banned_scope() {
  grep -Ei '\.(md|mdx)$' |
    grep -Ev '^(\.github/skills|brand)/' |
    grep -Evi '(^|/)style-guide\.mdx?$' |
    grep -Ev '(^|/)(dist|node_modules)/' || true
}

check_banned_word() {
  [ -f "${banned_words}" ] || die "banned-word list not found: ${banned_words}"
  resolve_content_links
  report_link_errors banned-word
  { grep -E '^(README\.md$|docs/|src/content/|site/src/content/)' "${tmp}/files" || true; linked_files; } |
    LC_ALL=C sort -u | banned_scope >"${tmp}/banned-list"
  readable banned-word banned <"${tmp}/banned-list"
  banned_scope <"${tmp}/banned-found" | LC_ALL=C sort -u >"${tmp}/banned-files"
  write_banned_awk
  awk_over "${tmp}/banned-files" -v words="${banned_words}" -f "${tmp}/banned.awk" "${banned_words}"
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
  local link pair want
  resolve_content_links
  report_link_errors docs-folders
  # The docs roots: the three fixed ones, and any folder a content link names.
  { printf '%s\n' docs src/content/docs site/src/content/docs; cat "${tmp}/content-roots"; } |
    LC_ALL=C sort -u >"${tmp}/docs-roots"
  grep -Ev '(^|/)(node_modules|dist)/' "${tmp}/files" | without_exceptions docs-folders |
    awk -F/ -v rootsfile="${tmp}/docs-roots" -v wrongnames="${WRONG_FOLDER_NAMES}" '
      function esc(s) { gsub(/%/, "%25", s); gsub(/,/, "%2C", s); gsub(/:/, "%3A", s); return s }
      BEGIN {
        npairs = split(wrongnames, pairs, " ")
        for (i = 1; i <= npairs; i++) { split(pairs[i], pair, ":"); wrong[pair[1]] = pair[2] }
        right["tutorials"] = 1; right["how-to"] = 1; right["reference"] = 1; right["explanation"] = 1
        while ((getline r < rootsfile) > 0) if (r != "") { roots[++nroots] = r; depth[nroots] = split(r, unused, "/") }
      }
      {
        # The folder directly under a docs root, for every root the file is
        # inside. Roots can nest: a content link may name a folder under docs/
        # (docs/site), and then a file is judged under docs/site and under
        # docs/ as well, so neither root hides a folder from the other.
        base = $NF
        for (k = 1; k <= nroots; k++) {
          if (index($0, roots[k] "/") != 1 || NF < depth[k] + 2) continue
          child = $(depth[k] + 1)
          dir = roots[k] "/" child
          if (!(dir in first)) { first[dir] = $0; order[++n] = dir; name[dir] = child; real[dir] = 0 }
          if (base != ".gitkeep" && base != ".keep" && base != ".gitignore") real[dir]++
        }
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

  # A tracked link directly under a docs root is one entry in the file list,
  # not a folder, so the pass above never sees it. Its name is still the URL
  # segment a site publishes the linked folder under, so a link to a folder is
  # judged by its name as a folder is. A link to one file is not a folder.
  #
  # A wrong-named link whose target is refused (absolute, or leaving the
  # repository) or leads to nothing tracked is reported here too, with the
  # reason and the name, unless this run already reported the link: inside a
  # site's content folder report_link_errors has, and one finding per link is
  # enough. Under plain docs/ no other rule reads the link at all.
  while IFS= read -r link; do
    case "${link}" in
      */*) ;;
      *) continue ;;
    esac
    grep -Fxq -- "${link%/*}" "${tmp}/docs-roots" || continue
    want=""
    for pair in ${WRONG_LINK_NAMES}; do
      if [ "${pair%%:*}" = "${link##*/}" ]; then want="${pair#*:}"; fi
    done
    [ -n "${want}" ] || continue
    resolve_link_path "${link}"
    if [ -n "${link_path}" ] && is_tracked "${link_path}"; then continue; fi
    if [ -n "${link_path}" ] && ! has_tracked_files "${link_path}"; then
      link_error="leads to ${link_path}, which is not a tracked file or folder of this repository"
      link_path=""
    fi
    if [ -z "${link_path}" ]; then
      if grep -Fxq -- "${link}" "${tmp}/file-link-reported"; then continue; fi
      printf '%s\n' "${link}" >>"${tmp}/file-link-reported"
      fail "${link}" 1 docs-folders "the link ${link} ${link_error}, and a link here must be named ${want}, not ${link##*/}"
      continue
    fi
    if link_excepted docs-folders "${link}" "${link_path}"; then continue; fi
    fail "${link}" 1 docs-folders "link ${link} must be named ${want}: a site publishes the folder it leads to (${link_path}/) under the link's name"
  done < <(grep -Ev '(^|/)(node_modules|dist)/' "${tmp}/links" || true)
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
