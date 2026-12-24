#!/usr/bin/env bash
# Tests for the shell scripts inside .github/workflows/brand-sync.yml.
#
# The scripts are not copied here: each test cuts the `run: |` block of a named
# step out of the workflow file and runs it as written. The scripts read
# everything from environment variables (no ${{ }} expression sits inside a
# run block), so they run unchanged outside Actions.
#
# What stands in for the outside world:
#
#   gh    a stub on PATH. It answers from the STUB_* variables and appends every
#         call to a log, so a test can assert what was and was not called.
#   git   the real git, against a local bare repository as `origin`.
#
# Needs jq, as the workflow itself does.
#
# Usage: bash brand/tests/workflow-tests.sh   (also run by run.sh)

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
workflow="${BRAND_SYNC_WORKFLOW:-${here}/../../.github/workflows/brand-sync.yml}"
canonical="${here}/fixtures/brand-css-copy/canonical.css"
page_builder="${here}/../style-guide-page.sh"

command -v jq >/dev/null 2>&1 || { echo "workflow-tests: jq is required"; exit 2; }

work="$(mktemp -d "${TMPDIR:-/tmp}/workflow-tests.XXXXXX")"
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

git_quiet() {
  git -c user.name=workflow-tests -c user.email=workflow-tests@example.invalid \
    -c commit.gpgsign=false "$@" >/dev/null 2>&1
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# ---- the stub gh --------------------------------------------------------------

mkdir -p "${work}/bin"
cat >"${work}/bin/gh" <<'STUB'
#!/usr/bin/env bash
# Stand-in for gh in the brand-sync tests.
#   STUB_LOG        every call is appended here, one per line
#   STUB_REPOS      file: the installation/repositories listing, as TSV
#   STUB_STATUS     file: lines `<repo> <lock path> <http status>`; a lookup
#                   that is not listed answers 404; status `none` answers
#                   nothing at all (a network failure)
#   STUB_OPEN_PR    the number `gh pr list` reports as open, or empty
#   STUB_GUIDES     folder: the canonical style guide at a commit, one file
#                   per commit, named by the commit
set -euo pipefail
echo "$*" >>"${STUB_LOG}"
case "$1 ${2:-}" in
  "api --paginate")
    cat "${STUB_REPOS}"
    ;;
  "api -i")
    path="${3#repos/}"
    repo="${path%%/contents/*}"
    lock="${path#*/contents/}"
    status="$(awk -v r="${repo}" -v l="${lock}" '$1 == r && $2 == l { print $3 }' "${STUB_STATUS}")"
    status="${status:-404}"
    [ "${status}" != "none" ] || exit 1
    printf 'HTTP/2.0 %s Stub\r\nContent-Type: application/json\r\n\r\n{}\n' "${status}"
    [ "${status}" = "200" ] || exit 1
    ;;
  "api repos/"*"/contents/"*)
    # The lookup without -i: all a caller learns is success or failure. Kept
    # so that these tests also run against a workflow that asks this way and
    # show what it does with a failure.
    path="${2#repos/}"
    status="$(awk -v r="${path%%/contents/*}" -v l="${path#*/contents/}" '$1 == r && $2 == l { print $3 }' "${STUB_STATUS}")"
    [ "${status:-404}" = "200" ] || exit 1
    echo "${path#*/contents/}"
    ;;
  "api -H")
    # The canonical guide at a commit, raw: `api -H <accept>
    # repos/<source>/contents/STYLE-GUIDE.md?ref=<commit>`. Answered from the
    # file ${STUB_GUIDES}/<commit>; a commit with no file is a 404.
    ref="${4##*ref=}"
    [ -f "${STUB_GUIDES:-/nonexistent}/${ref}" ] || exit 1
    cat "${STUB_GUIDES}/${ref}"
    ;;
  "api users/"*)
    echo "424242"
    ;;
  "api --method")
    echo "https://github.invalid/pull/${STUB_OPEN_PR}"
    ;;
  "pr list")
    [ -z "${STUB_OPEN_PR:-}" ] || echo "${STUB_OPEN_PR}"
    ;;
  "pr close" | "pr create")
    ;;
  *)
    echo "stub gh: unexpected call: $*" >&2
    exit 64
    ;;
esac
STUB
chmod +x "${work}/bin/gh"

# ---- discover: only a 404 means "no lock file" --------------------------------

run_block "Discover repositories that hold a lock file" >"${work}/discover.sh"
if [ -s "${work}/discover.sh" ]; then
  ok "the discover script is found in the workflow"
else
  not_ok "the discover script is found in the workflow" "no run block cut from ${workflow}"
fi

tab="$(printf '\t')"
cat >"${work}/repos.tsv" <<EOF
example-org/.github${tab}main${tab}false
example-org/site-a${tab}main${tab}false
example-org/site-b${tab}trunk${tab}false
example-org/no-site${tab}main${tab}false
example-org/old-site${tab}main${tab}true
EOF

# discover <status file>: run the discover script; exit code in `code`, the
# step output in ${work}/output, the log in ${work}/discover.log.
discover() {
  mkdir -p "${work}/discover-cwd"
  : >"${work}/output"
  : >"${work}/gh.log"
  code=0
  (cd "${work}/discover-cwd" &&
    env PATH="${work}/bin:${PATH}" STUB_LOG="${work}/gh.log" STUB_REPOS="${work}/repos.tsv" \
      STUB_STATUS="$1" GH_TOKEN=stub ONLY_REPO="" SELF="example-org/.github" \
      GITHUB_OUTPUT="${work}/output" bash "${work}/discover.sh") >"${work}/discover.log" 2>&1 || code=$?
}

cat >"${work}/status-ok" <<'EOF'
example-org/site-a src/styles/mif-brand.css.lock 200
example-org/site-b site/src/styles/mif-brand.css.lock 200
example-org/old-site src/styles/mif-brand.css.lock 200
EOF
discover "${work}/status-ok"
matrix="$(sed -n 's/^matrix=//p' "${work}/output")"
want='{"include":[{"repo":"example-org/site-a","name":"site-a","branch":"main","locks":"src/styles/mif-brand.css.lock"},{"repo":"example-org/site-b","name":"site-b","branch":"trunk","locks":"site/src/styles/mif-brand.css.lock"}]}'
if [ "${code}" -eq 0 ] && [ "${matrix}" = "${want}" ]; then
  ok "discover: 200 is a site repository, 404 is not, archived and self are skipped"
else
  not_ok "discover: 200 is a site repository, 404 is not, archived and self are skipped" \
    "exit code ${code}" "matrix: ${matrix}" "$(cat "${work}/discover.log")"
fi

# The style guide page is found the same way, by its lock file: beside a
# stylesheet lock, or alone.
cat >>"${work}/repos.tsv" <<EOF
example-org/docs-only${tab}main${tab}false
EOF
cat >"${work}/status-page" <<'EOF'
example-org/site-a src/styles/mif-brand.css.lock 200
example-org/site-a docs/reference/style-guide.md.lock 200
example-org/docs-only docs/reference/style-guide.md.lock 200
example-org/old-site docs/reference/style-guide.md.lock 200
EOF
discover "${work}/status-page"
matrix="$(sed -n 's/^matrix=//p' "${work}/output")"
want='{"include":[{"repo":"example-org/site-a","name":"site-a","branch":"main","locks":"src/styles/mif-brand.css.lock docs/reference/style-guide.md.lock"},{"repo":"example-org/docs-only","name":"docs-only","branch":"main","locks":"docs/reference/style-guide.md.lock"}]}'
if [ "${code}" -eq 0 ] && [ "${matrix}" = "${want}" ]; then
  ok "discover: a style guide page lock is found, beside a stylesheet lock or alone; archived is skipped"
else
  not_ok "discover: a style guide page lock is found, beside a stylesheet lock or alone; archived is skipped" \
    "exit code ${code}" "matrix: ${matrix}" "$(cat "${work}/discover.log")"
fi

cat >"${work}/status-bad" <<'EOF'
example-org/site-a docs/reference/style-guide.md.lock 403
EOF
discover "${work}/status-bad"
if [ "${code}" -ne 0 ] && grep -q '^::error::example-org/site-a: reading docs/reference/style-guide.md.lock' "${work}/discover.log" &&
  ! grep -q '^matrix=' "${work}/output"; then
  ok "discover: a page lock lookup that answers 403 fails the step and writes no matrix"
else
  not_ok "discover: a page lock lookup that answers 403 fails the step and writes no matrix" \
    "exit code ${code}" "output: $(cat "${work}/output")" "$(cat "${work}/discover.log")"
fi

for bad in 403 500 none; do
  cat >"${work}/status-bad" <<EOF
example-org/site-a src/styles/mif-brand.css.lock 200
example-org/site-b site/src/styles/mif-brand.css.lock ${bad}
EOF
  discover "${work}/status-bad"
  if [ "${code}" -ne 0 ] && grep -q '^::error::example-org/site-b: reading site/src/styles/mif-brand.css.lock' "${work}/discover.log" &&
    ! grep -q '^matrix=' "${work}/output"; then
    ok "discover: a lookup that answers ${bad} fails the step and writes no matrix"
  else
    not_ok "discover: a lookup that answers ${bad} fails the step and writes no matrix" \
      "exit code ${code}" "output: $(cat "${work}/output")" "$(cat "${work}/discover.log")"
  fi
done

# ---- sync: a stale pull request is closed when the target is in sync ----------

run_block "Replace the copies, rewrite the locks, open or update the pull request" >"${work}/sync.sh"
if [ -s "${work}/sync.sh" ]; then
  ok "the sync script is found in the workflow"
else
  not_ok "the sync script is found in the workflow" "no run block cut from ${workflow}"
fi

commit="89abcdef0123456789abcdef0123456789abcdef"
sha256="$(sha256_of "${canonical}")"

# The canonical style guide of these tests, and the page a site keeps of it.
guide_text='# Example style guide

The rules, with [a link](brand/mif-brand.css).
'
page_frontmatter='---
title: Example style guide
description: The page keeps this frontmatter.
---'
old_commit="0000000000000000000000000000000000000001"

# make_target <name> <in-sync|out-of-sync> <with-branch|no-branch>
#   [<no-page|page-current|page-stale|page-edited|page-wrong-commit>]: a bare
# `origin` whose main holds a copy and its lock, and a workspace laid out as
# the job's: canonical/ and target/. With a page state, main also holds the
# style guide page and its lock: current (built from the canonical guide at an
# earlier commit), stale (built from an earlier text of the guide), edited by
# hand, or current but with a lock whose commit does not hold that text. The
# folder guides/ holds what the canonical repository answers for the guide at
# the lock's commit.
make_target() {
  local ws="${work}/$1" seed="${work}/$1-seed" page_state="${4:-no-page}"
  mkdir -p "${ws}/canonical/brand" "${ws}/tmp" "${ws}/guides" "${seed}/src/styles"
  cp "${canonical}" "${ws}/canonical/brand/mif-brand.css"
  cp "${page_builder}" "${ws}/canonical/brand/style-guide-page.sh"
  printf '%s' "${guide_text}" >"${ws}/canonical/STYLE-GUIDE.md"
  if [ "${page_state}" != "no-page" ]; then
    mkdir -p "${seed}/docs/reference"
    printf '%s\n\nNot built yet.\n' "${page_frontmatter}" >"${seed}/docs/reference/style-guide.md"
    if [ "${page_state}" = "page-stale" ]; then
      printf '# Example style guide\n\nAn earlier text.\n' >"${ws}/tmp/earlier-guide.md"
    else
      cp "${ws}/canonical/STYLE-GUIDE.md" "${ws}/tmp/earlier-guide.md"
    fi
    bash "${page_builder}" "${ws}/tmp/earlier-guide.md" "${seed}/docs/reference/style-guide.md" \
      "${seed}/docs/reference/style-guide.md.lock" "example-org/.github" "${old_commit}" >/dev/null
    if [ "${page_state}" = "page-edited" ]; then
      printf 'A line added by hand.\n' >>"${seed}/docs/reference/style-guide.md"
    fi
    if [ "${page_state}" = "page-wrong-commit" ]; then
      printf '# Example style guide\n\nWhat that commit really holds.\n' >"${ws}/guides/${old_commit}"
    else
      cp "${ws}/tmp/earlier-guide.md" "${ws}/guides/${old_commit}"
    fi
  fi
  git init -q --bare "${ws}/origin.git"
  git -C "${ws}/origin.git" symbolic-ref HEAD refs/heads/main
  git -C "${seed}" init -q
  git -C "${seed}" symbolic-ref HEAD refs/heads/main
  if [ "$2" = "in-sync" ]; then
    cp "${canonical}" "${seed}/src/styles/mif-brand.css"
    printf '{\n  "source": "example-org/.github",\n  "path": "brand/mif-brand.css",\n  "commit": "%s",\n  "sha256": "%s"\n}\n' \
      "0000000000000000000000000000000000000001" "${sha256}" >"${seed}/src/styles/mif-brand.css.lock"
  else
    printf ':root { --old: 1; }\n' >"${seed}/src/styles/mif-brand.css"
    printf '{\n  "source": "example-org/.github",\n  "path": "brand/mif-brand.css",\n  "commit": "%s",\n  "sha256": "%s"\n}\n' \
      "0000000000000000000000000000000000000001" "$(sha256_of "${seed}/src/styles/mif-brand.css")" \
      >"${seed}/src/styles/mif-brand.css.lock"
  fi
  git -C "${seed}" add -A
  git_quiet -C "${seed}" commit -q -m "site"
  git_quiet -C "${seed}" push -q "${ws}/origin.git" main
  if [ "$3" = "with-branch" ]; then
    # A sync branch from an earlier canonical commit.
    git -C "${seed}" checkout -q -b chore/brand-sync
    printf ':root { --stale: 1; }\n' >"${seed}/src/styles/mif-brand.css"
    git -C "${seed}" add -A
    git_quiet -C "${seed}" commit -q -m "stale sync"
    git_quiet -C "${seed}" push -q "${ws}/origin.git" chore/brand-sync
  fi
  git_quiet clone -q "${ws}/origin.git" "${ws}/target"
}

# sync <name> <open pr number or ''> <dry run: true|false>. The lock files the
# job was given are in `locks`.
locks="src/styles/mif-brand.css.lock"
sync() {
  local ws="${work}/$1"
  : >"${work}/gh.log"
  code=0
  (cd "${ws}" &&
    env PATH="${work}/bin:${PATH}" STUB_LOG="${work}/gh.log" STUB_OPEN_PR="$2" GH_TOKEN=stub \
      STUB_GUIDES="${ws}/guides" \
      GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false \
      APP_SLUG=stub-app REPO="example-org/site-a" BASE=main LOCKS="${locks}" \
      SOURCE="example-org/.github" COMMIT="${commit}" DRY_RUN="$3" \
      GITHUB_WORKSPACE="${ws}" RUNNER_TEMP="${ws}/tmp" bash "${work}/sync.sh") >"${work}/sync.log" 2>&1 || code=$?
}

has_branch() {
  git -C "${work}/$1/origin.git" rev-parse -q --verify refs/heads/chore/brand-sync >/dev/null 2>&1
}

# check <label> <condition...>: the condition is a command.
check() {
  local label="$1"
  shift
  if "$@"; then
    ok "${label}"
  else
    not_ok "${label}" "exit code of the script: ${code}" "gh calls:" "$(cat "${work}/gh.log")" "output:" "$(cat "${work}/sync.log")"
  fi
}
exited() { [ "${code}" -eq "$1" ]; }
called() { grep -q -- "$1" "${work}/gh.log"; }
not_called() { ! grep -q -- "$1" "${work}/gh.log"; }
branch_gone() { ! has_branch "$1"; }

make_target stale in-sync with-branch
sync stale 7 false
check "sync, target in sync, stale pull request open: the script succeeds" exited 0
check "sync, target in sync, stale pull request open: the pull request is closed" called '^pr close 7 --repo example-org/site-a --comment '
check "sync, target in sync, stale pull request open: the comment says why" called 'already holds the canonical'
check "sync, target in sync, stale pull request open: the branch is deleted" branch_gone stale
check "sync, target in sync, stale pull request open: no pull request is opened" not_called '^pr create'

make_target leftover in-sync with-branch
sync leftover "" false
check "sync, target in sync, stale branch without a pull request: the branch is deleted" branch_gone leftover
check "sync, target in sync, stale branch without a pull request: nothing is closed" not_called '^pr close'

make_target dry in-sync with-branch
sync dry 7 true
check "sync, dry run: the stale pull request is left open" not_called '^pr close'
check "sync, dry run: the stale branch is left in place" has_branch dry
check "sync, dry run: the log says what would be done" grep -q 'stale pull request #7 would be closed' "${work}/sync.log"

make_target clean in-sync no-branch
sync clean "" false
check "sync, target in sync, nothing stale: the script succeeds" exited 0
check "sync, target in sync, nothing stale: nothing is closed or opened" not_called '^pr \(close\|create\)'

# The ordinary path still works: an out-of-date target gets a branch and a
# pull request, and its lock records the canonical commit.
make_target behind out-of-sync no-branch
sync behind "" false
check "sync, target out of date: the script succeeds" exited 0
check "sync, target out of date: the branch is pushed" has_branch behind
check "sync, target out of date: a pull request is opened" called '^pr create --repo example-org/site-a --base main --head chore/brand-sync '
pushed_lock="$(git -C "${work}/behind/origin.git" show chore/brand-sync:src/styles/mif-brand.css.lock 2>/dev/null || true)"
want_lock="$(printf '{\n  "source": "example-org/.github",\n  "path": "brand/mif-brand.css",\n  "commit": "%s",\n  "sha256": "%s"\n}' "${commit}" "${sha256}")"
if [ "${pushed_lock}" = "${want_lock}" ] &&
  git -C "${work}/behind/origin.git" show chore/brand-sync:src/styles/mif-brand.css 2>/dev/null | cmp -s - "${canonical}"; then
  ok "sync, target out of date: the pushed copy is the canonical file and the lock records its commit and sha256"
else
  not_ok "sync, target out of date: the pushed copy is the canonical file and the lock records its commit and sha256" \
    "lock on the branch:" "${pushed_lock}" "$(cat "${work}/sync.log")"
fi

make_target update out-of-sync with-branch
sync update 7 false
check "sync, target out of date, pull request already open: it is updated, not closed" called '^api --method PATCH repos/example-org/site-a/pulls/7 '
check "sync, target out of date, pull request already open: no second pull request" not_called '^pr \(close\|create\)'

# ---- sync: the style guide page -------------------------------------------------

locks="src/styles/mif-brand.css.lock docs/reference/style-guide.md.lock"
page="docs/reference/style-guide.md"
# on_branch <name> <path>: the file as the pushed sync branch holds it.
on_branch() { git -C "${work}/$1/origin.git" show "chore/brand-sync:$2" 2>/dev/null; }
changed_files() { git -C "${work}/$1/origin.git" diff --name-only main chore/brand-sync 2>/dev/null | LC_ALL=C sort | tr '\n' ' '; }
branch_changes() { [ "$(changed_files "$1")" = "$2" ]; }
branch_page_has() { on_branch "$1" "${page}" | grep -Fq -- "$2"; }
guide_sha256="$(printf '%s' "${guide_text}" | { if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi; } | awk '{print $1}')"

make_target page-stale in-sync no-branch page-stale
sync page-stale "" false
check "sync, page out of date: the script succeeds" exited 0
check "sync, page out of date: a pull request is opened on the same branch" called '^pr create --repo example-org/site-a --base main --head chore/brand-sync '
check "sync, page out of date: the title names the style guide page" called '--title chore(brand): sync the style guide page from example-org/.github'
check "sync, page out of date: only the page and its lock change" branch_changes page-stale "${page} ${page}.lock "
check "sync, page out of date: the page holds the canonical text, links made absolute" branch_page_has page-stale \
  'The rules, with [a link](https://github.com/example-org/.github/blob/main/brand/mif-brand.css).'
check "sync, page out of date: the page names the canonical commit" branch_page_has page-stale "/blob/${commit}/STYLE-GUIDE.md)."
check "sync, page out of date: the page keeps its own frontmatter" branch_page_has page-stale 'description: The page keeps this frontmatter.'
want_lock="$(printf '{\n  "source": "example-org/.github",\n  "path": "STYLE-GUIDE.md",\n  "commit": "%s",\n  "sha256": "%s"\n}' "${commit}" "${guide_sha256}")"
if [ "$(on_branch page-stale "${page}.lock")" = "${want_lock}" ]; then
  ok "sync, page out of date: the lock records the canonical commit and the guide's sha256"
else
  not_ok "sync, page out of date: the lock records the canonical commit and the guide's sha256" \
    "lock on the branch:" "$(on_branch page-stale "${page}.lock")" "$(cat "${work}/sync.log")"
fi

make_target page-current in-sync no-branch page-current
sync page-current "" false
check "sync, page and stylesheet current: the script succeeds" exited 0
check "sync, page and stylesheet current: nothing is opened or closed" not_called '^pr \(close\|create\)'
check "sync, page and stylesheet current: no branch is pushed" branch_gone page-current

make_target page-current-stale-pr in-sync with-branch page-current
sync page-current-stale-pr 7 false
check "sync, page and stylesheet current, stale pull request open: it is closed" called '^pr close 7 --repo example-org/site-a --comment '
check "sync, page and stylesheet current, stale pull request open: the branch is deleted" branch_gone page-current-stale-pr

make_target page-edited in-sync no-branch page-edited
sync page-edited "" false
check "sync, page edited by hand: a pull request is opened" called '^pr create '
check "sync, page edited by hand: only the page changes, back to the canonical text" branch_changes page-edited "${page} "
if on_branch page-edited "${page}" | grep -Fq 'A line added by hand.'; then
  not_ok "sync, page edited by hand: the added line is gone" "$(on_branch page-edited "${page}")"
else
  ok "sync, page edited by hand: the added line is gone"
fi

make_target both out-of-sync no-branch page-stale
sync both "" false
check "sync, stylesheet and page out of date: one pull request" called '^pr create '
check "sync, stylesheet and page out of date: the title names both" called '--title chore(brand): sync mif-brand.css and the style guide page from example-org/.github'
check "sync, stylesheet and page out of date: all four files change" branch_changes both \
  "${page} ${page}.lock src/styles/mif-brand.css src/styles/mif-brand.css.lock "

make_target css-only out-of-sync no-branch page-current
sync css-only "" false
check "sync, stylesheet out of date, page current: the page is left alone" branch_changes css-only \
  "src/styles/mif-brand.css src/styles/mif-brand.css.lock "
check "sync, stylesheet out of date, page current: the title is the stylesheet's" called '--title chore(brand): sync mif-brand.css from example-org/.github'

make_target page-dry in-sync no-branch page-stale
sync page-dry "" true
check "sync, page out of date, dry run: nothing is pushed or opened" not_called '^pr create'
check "sync, page out of date, dry run: no branch" branch_gone page-dry

# A page lock with no page beside it is an error, not a skip.
make_target page-missing in-sync no-branch page-current
git -C "${work}/page-missing/target" rm -q "${page}"
git_quiet -C "${work}/page-missing/target" commit -q -m "remove the page"
sync page-missing "" false
check "sync, lock without a page: the step fails" exited 1
check "sync, lock without a page: the failure names the page" grep -q "^::error::example-org/site-a: the style guide page ${page} could not be built" "${work}/sync.log"
check "sync, lock without a page: nothing is opened" not_called '^pr create'

# A page that cannot be built does not hold back the stylesheet: the copy is
# synced and its pull request opened, and then the step fails for the page.
make_target page-fails out-of-sync no-branch page-current
git -C "${work}/page-fails/target" rm -q "${page}"
git_quiet -C "${work}/page-fails/target" commit -q -m "remove the page"
git_quiet -C "${work}/page-fails/target" push -q origin main
sync page-fails "" false
check "sync, page fails, stylesheet out of date: the stylesheet pull request is opened" called '^pr create --repo example-org/site-a --base main --head chore/brand-sync '
check "sync, page fails, stylesheet out of date: the branch carries the stylesheet and its lock" branch_changes page-fails \
  "src/styles/mif-brand.css src/styles/mif-brand.css.lock "
check "sync, page fails, stylesheet out of date: the step fails after that" exited 1
check "sync, page fails, stylesheet out of date: the failure names the page" grep -q "^::error::example-org/site-a: the style guide page ${page} could not be built" "${work}/sync.log"

# A page that could not be built says nothing about whether the target is in
# sync, so a stale pull request is left open.
make_target page-fails-stale-pr in-sync with-branch page-current
git -C "${work}/page-fails-stale-pr/target" rm -q "${page}"
git_quiet -C "${work}/page-fails-stale-pr/target" commit -q -m "remove the page"
sync page-fails-stale-pr 7 false
check "sync, page fails, stale pull request open: it is not closed" not_called '^pr close'
check "sync, page fails, stale pull request open: the step fails" exited 1

# A kept lock is checked: its commit must hold STYLE-GUIDE.md with the lock's
# sha256. One that does not is written again, with the canonical commit.
make_target page-current-checked in-sync no-branch page-current
sync page-current-checked "" false
check "sync, lock's commit holds the guide: the canonical repository is asked for it" called "contents/STYLE-GUIDE.md?ref=${old_commit}"
check "sync, lock's commit holds the guide: nothing is opened" not_called '^pr create'

make_target wrong-commit in-sync no-branch page-wrong-commit
sync wrong-commit "" false
check "sync, lock's commit does not hold the guide: a pull request is opened" called '^pr create '
check "sync, lock's commit does not hold the guide: the page and the lock are written again" branch_changes wrong-commit "${page} ${page}.lock "
check "sync, lock's commit does not hold the guide: the page names the canonical commit" branch_page_has wrong-commit "/blob/${commit}/STYLE-GUIDE.md)."
if [ "$(on_branch wrong-commit "${page}.lock")" = "${want_lock}" ]; then
  ok "sync, lock's commit does not hold the guide: the lock records the canonical commit"
else
  not_ok "sync, lock's commit does not hold the guide: the lock records the canonical commit" \
    "lock on the branch:" "$(on_branch wrong-commit "${page}.lock")" "$(cat "${work}/sync.log")"
fi

make_target unknown-commit in-sync no-branch page-current
rm "${work}/unknown-commit/guides/${old_commit}"
sync unknown-commit "" false
check "sync, lock's commit is not in the canonical repository: the lock is written again" branch_changes unknown-commit "${page} ${page}.lock "

echo
echo "workflow tests: ${passed} passed, ${failed} failed"
[ "${failed}" -eq 0 ]
