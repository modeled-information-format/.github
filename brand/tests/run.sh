#!/usr/bin/env bash
# Tests for brand/style-gate.sh.
#
# brand/tests/fixtures/<rule-id>/ holds tiny invented repository trees:
#
#   pass*/          the gate must exit 0 on it
#   fail*/          the gate must exit 1 on it, and report exactly the
#                   findings listed in the file fail*.expect beside it
#   fail*.expect    one finding per line: `<file> <line>`
#   <tree>.repository  (optional, beside a tree) the repository the tree is
#                   checked as, `owner/name`: a stated exception applies to one
#                   repository only. Without it the repository is unknown.
#   <tree>.folder   (optional, beside a tree) the folder of the tree the gate
#                   is run on, when that is not its top. Findings then name
#                   files relative to that folder.
#   setup.sh        (optional, inside a tree) run in the copied tree, then
#                   removed; it makes build-output folders and links that are
#                   not stored. A file it writes outside the tree (`../`) lands
#                   in the temporary folder of this run, and stands for a file
#                   outside the repository.
#
# Each tree is copied to a temporary folder and made a git repository there,
# because the gate reads only git-tracked files. Nothing is fetched: the
# brand-css-copy fixtures compare against fixtures/brand-css-copy/canonical.css
# through STYLE_GATE_CANONICAL_FILE.
#
# After the fixture trees come the tests that need more than a tree:
#
#   - a lock's commit must be on the canonical default branch. Tested twice,
#     offline: against a local canonical clone made here, with a merged and an
#     unmerged commit (STYLE_GATE_CANONICAL_GIT), and against the GitHub API
#     path with a stand-in `curl` that answers the compare request.
#   - the page built from the real STYLE-GUIDE.md passes the gate, and fails
#     with one bare hex value added.
#   - hex-color loses no finding of the gate as it was at commit 38b76e2
#     (brand/tests/baseline/), except those hex-color-drops.allow names.
#   - brand/tests/workflow-tests.sh: the two shell scripts inside
#     .github/workflows/brand-sync.yml, run as written against a stub `gh`.
#   - brand/tests/style-guide-page-tests.sh: brand/style-guide-page.sh, which
#     builds the site page that publishes STYLE-GUIDE.md and its lock.
#   - brand/tests/pin-check-tests.sh: the shell script inside
#     .github/workflows/pin-check.yml, run as written against invented
#     workflow files.
#
# Usage: bash brand/tests/run.sh

set -euo pipefail

# The gate is run in a UTF-8 locale when the machine has one, because that is
# where an awk that reads characters, not bytes, can fail on a line. The
# runner's own sed, grep and sort read bytes.
gate_locale=""
for candidate in "${LC_ALL:-}" "${LC_CTYPE:-}" "${LANG:-}" en_US.UTF-8 C.UTF-8; do
  case "${candidate}" in
    *[Uu][Tt][Ff]-8 | *[Uu][Tt][Ff]8)
      if locale -a 2>/dev/null | grep -Fxiq -- "${candidate}" ||
        locale -a 2>/dev/null | grep -Fxiq -- "$(printf '%s' "${candidate}" | sed 's/[Uu][Tt][Ff]-8$/utf8/')"; then
        gate_locale="${candidate}"
        break
      fi
      ;;
  esac
done
export LC_ALL=C

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
gate="${here}/../style-gate.sh"
fixtures="${here}/fixtures"
canonical="${fixtures}/brand-css-copy/canonical.css"

work="$(mktemp -d "${TMPDIR:-/tmp}/style-gate-tests.XXXXXX")"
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

# prepare <fixture tree> <destination>: copy the tree and track every file.
prepare() {
  mkdir -p "$2"
  cp -R "$1/." "$2/"
  if [ -f "$2/setup.sh" ]; then
    (cd "$2" && bash ./setup.sh)
    rm "$2/setup.sh"
  fi
  git -C "$2" init -q
  # -f: a contributor's global gitignore must not drop fixture files.
  git -C "$2" add -A -f
}

# run_gate <repo> <args...>: run the gate with a clean environment; the output
# goes to ${work}/out and the exit code to the variable `code`. The canonical
# stylesheet is the fixture file unless `gate_env` holds other settings (as
# NAME=value words), in which case those are used instead.
gate_env=()
run_gate() {
  local repo="$1"
  shift
  code=0
  if [ "${#gate_env[@]}" -eq 0 ]; then
    gate_env=("STYLE_GATE_CANONICAL_FILE=${canonical}")
  fi
  env -u GITHUB_REPOSITORY -u GITHUB_ACTIONS -u STYLE_GATE_REPOSITORY \
    -u GH_TOKEN -u GITHUB_TOKEN -u GITHUB_API_URL \
    -u STYLE_GATE_CANONICAL_FILE -u STYLE_GATE_CANONICAL_GIT -u STYLE_GATE_CANONICAL_BRANCH \
    -u STYLE_GATE_BANNED_WORDS -u LC_ALL ${gate_locale:+"LC_ALL=${gate_locale}"} "${gate_env[@]}" \
    bash "${gate}" "$@" "${repo}" >"${work}/out" 2>&1 || code=$?
  gate_env=()
}

# expect_gate <label> <exit code> <text the output must hold, or ''>: check the
# last run_gate.
expect_gate() {
  if [ "${code}" -ne "$2" ]; then
    not_ok "$1" "exit code ${code}, expected $2" "$(cat "${work}/out")"
  elif [ -n "$3" ] && ! grep -Fq -- "$3" "${work}/out"; then
    not_ok "$1" "the output does not hold: $3" "$(cat "${work}/out")"
  else
    ok "$1"
  fi
}

for rule_dir in "${fixtures}"/*/; do
  rule="$(basename "${rule_dir}")"
  seen_pass=0
  seen_fail=0
  for tree in "${rule_dir}"*/; do
    name="$(basename "${tree}")"
    label="${rule}/${name}"
    repo="${work}/${rule}-${name}"
    prepare "${tree%/}" "${repo}"
    if [ -f "${rule_dir}${name}.repository" ]; then
      gate_env=("STYLE_GATE_CANONICAL_FILE=${canonical}" "STYLE_GATE_REPOSITORY=$(cat "${rule_dir}${name}.repository")")
    fi
    target="${repo}"
    if [ -f "${rule_dir}${name}.folder" ]; then
      target="${repo}/$(cat "${rule_dir}${name}.folder")"
    fi
    run_gate "${target}" --only "${rule}"

    case "${name}" in
      pass*)
        seen_pass=1
        if [ "${code}" -eq 0 ]; then
          ok "${label} exits 0"
        else
          not_ok "${label} exits 0" "exit code ${code}" "$(cat "${work}/out")"
        fi
        ;;
      fail*)
        seen_fail=1
        expect="${rule_dir}${name}.expect"
        if [ ! -f "${expect}" ]; then
          not_ok "${label} has an .expect file" "missing ${expect}"
          continue
        fi
        if [ "${code}" -eq 1 ]; then
          ok "${label} exits 1"
        else
          not_ok "${label} exits 1" "exit code ${code}" "$(cat "${work}/out")"
        fi

        # Every finding names a file, a line and this rule, and has a message.
        total="$(grep -c '^::error' "${work}/out" || true)"
        formed="$(grep -Ec "^::error file=[^,]+,line=[0-9]+::${rule}: .+" "${work}/out" || true)"
        if [ "${total}" -gt 0 ] && [ "${total}" -eq "${formed}" ]; then
          ok "${label} names file, line and rule in all ${total} findings"
        else
          not_ok "${label} names file, line and rule in every finding" \
            "${formed} of ${total} findings are well formed" "$(cat "${work}/out")"
        fi

        # The findings are exactly the expected ones: none missing, none extra.
        awk 'NF { printf "file=%s,line=%s\n", $1, $2 }' "${expect}" | sort >"${work}/want"
        sed -n 's/^::error \(file=[^,]*,line=[0-9]*\)::.*/\1/p' "${work}/out" | sort >"${work}/got"
        if diff "${work}/want" "${work}/got" >"${work}/diff" 2>&1; then
          ok "${label} reports exactly the expected findings"
        else
          not_ok "${label} reports exactly the expected findings" \
            "diff (< expected, > reported):" "$(cat "${work}/diff")"
        fi
        ;;
      *)
        not_ok "${label}" "a fixture tree must be named pass* or fail*"
        ;;
    esac
  done
  if [ "${seen_pass}" -eq 1 ] && [ "${seen_fail}" -eq 1 ]; then
    ok "${rule} has a passing and a failing fixture"
  else
    not_ok "${rule} has a passing and a failing fixture"
  fi
done

# --- behavior that is not tied to one rule -------------------------------------

# A failure in one rule is not reported when another rule is selected.
repo="${work}/required-files-fail"
run_gate "${repo}" --only hex-color
if [ "${code}" -eq 0 ]; then
  ok "--only runs the selected rule and no other"
else
  not_ok "--only runs the selected rule and no other" "exit code ${code}" "$(cat "${work}/out")"
fi

# Without --only every rule runs, and all failures are reported in one run.
repo="${work}/all-rules"
mkdir -p "${repo}"
cp -R "${fixtures}/adr-location/fail/." "${repo}/"
cp -R "${fixtures}/docs-folders/fail/." "${repo}/"
git -C "${repo}" init -q
git -C "${repo}" add -A -f
run_gate "${repo}"
rules_hit="$(sed -n 's/^::error [^:]*::\([a-z-]*\): .*/\1/p' "${work}/out" | sort -u | tr '\n' ' ')"
if [ "${code}" -eq 1 ] && [ "${rules_hit}" = "adr-location docs-folders required-files " ]; then
  ok "one run reports the failures of every rule"
else
  not_ok "one run reports the failures of every rule" "exit code ${code}; rules: ${rules_hit}" "$(cat "${work}/out")"
fi

# With no argument the gate checks the folder it is run in.
code=0
(cd "${work}/required-files-pass" &&
  env -u GITHUB_REPOSITORY bash "${gate}" --only required-files) >"${work}/out" 2>&1 || code=$?
if [ "${code}" -eq 0 ]; then
  ok "the repo root defaults to the current folder"
else
  not_ok "the repo root defaults to the current folder" "exit code ${code}" "$(cat "${work}/out")"
fi

# An unknown rule id is a usage error, not a pass.
run_gate "${work}/required-files-pass" --only no-such-rule
if [ "${code}" -eq 2 ]; then
  ok "an unknown rule id exits 2"
else
  not_ok "an unknown rule id exits 2" "exit code ${code}" "$(cat "${work}/out")"
fi

# A folder that is not a git repository is an error, not a pass.
mkdir -p "${work}/not-a-repo"
run_gate "${work}/not-a-repo"
if [ "${code}" -eq 2 ]; then
  ok "a folder that is not a git repository exits 2"
else
  not_ok "a folder that is not a git repository exits 2" "exit code ${code}" "$(cat "${work}/out")"
fi

# --- the real style guide page passes the gate ---------------------------------

# The guide documents colors and markup in code spans. A site publishes it as
# a page (brand/style-guide-page.sh builds it), and that site's gate reads the
# page. So the page built from the real STYLE-GUIDE.md of this commit must
# pass every rule that reads a page, as Markdown and as MDX.
#
# The control: the same page with one line added, a bare hex value in prose,
# must fail on that line. Without it this test would pass if the gate read
# nothing.
guide="${here}/../../STYLE-GUIDE.md"
for ext in md mdx; do
  repo="${work}/guide-page-${ext}"
  page="docs/reference/style-guide.${ext}"
  mkdir -p "${repo}/docs/reference" "${repo}/src/content"
  printf -- '---\ntitle: MIF style guide\ndescription: The style standard.\n---\n\nAn old body.\n' \
    >"${repo}/${page}"
  ln -s ../../docs "${repo}/src/content/docs"
  if bash "${here}/../style-guide-page.sh" "${guide}" "${repo}/${page}" \
    "${repo}/${page}.lock" modeled-information-format/.github \
    0123456789abcdef0123456789abcdef01234567 >"${work}/out" 2>&1; then
    git -C "${repo}" init -q
    git -C "${repo}" add -A -f
    run_gate "${repo}" --only hex-color,banned-word,docs-folders
    expect_gate "the page built from the real STYLE-GUIDE.md passes the gate (.${ext})" 0 ""

    control="${work}/guide-page-${ext}-control"
    cp -R "${repo}" "${control}"
    printf '\nThe accent is #34d3e8 in prose.\n' >>"${control}/${page}"
    git -C "${control}" add -A -f
    last="$(wc -l <"${control}/${page}" | tr -d ' ')"
    run_gate "${control}" --only hex-color
    expect_gate "control: the same page with a bare hex value added fails on that line (.${ext})" 1 \
      "::error file=${page},line=${last}::hex-color: hard-coded hex color #34d3e8"
  else
    not_ok "the page built from the real STYLE-GUIDE.md passes the gate (.${ext})" \
      "style-guide-page.sh failed" "$(cat "${work}/out")"
  fi
done

# --- hex-color reports everything the earlier gate reported --------------------

# brand/tests/baseline/style-gate-38b76e2.sh is brand/style-gate.sh as it was
# at commit 38b76e2 of this repository, byte for byte. Both gates are run,
# hex-color only, over every hex-color fixture tree and over the two style
# guide pages built above. A finding is a file, a line and a token.
#
# The gate may report more than the baseline. It may report less only where
# brand/tests/baseline/hex-color-drops.allow names the finding, one per line:
#
#   <tree> <file> <line> <token>   # why it is no longer reported
#
# A finding the baseline reports, the gate does not, and the list does not
# name fails this test. So does a line of the list that is not such a finding,
# so the list cannot grow stale.
baseline="${here}/baseline/style-gate-38b76e2.sh"
allow="${here}/baseline/hex-color-drops.allow"
# findings_of <gate script> <repo>: `<file> <line> <token>` per finding, sorted.
findings_of() {
  env -u GITHUB_REPOSITORY -u GITHUB_ACTIONS -u STYLE_GATE_REPOSITORY \
    -u GH_TOKEN -u GITHUB_TOKEN -u GITHUB_API_URL \
    -u STYLE_GATE_CANONICAL_FILE -u STYLE_GATE_CANONICAL_GIT -u STYLE_GATE_CANONICAL_BRANCH \
    -u STYLE_GATE_BANNED_WORDS -u LC_ALL ${gate_locale:+"LC_ALL=${gate_locale}"} \
    bash "$1" --only hex-color "$2" >"${work}/findings-raw" 2>&1 || true
  sed -n 's/^::error file=\([^,]*\),line=\([0-9]*\)::hex-color: hard-coded hex color \(#[0-9a-fA-F]*\);.*/\1 \2 \3/p' "${work}/findings-raw" |
    sort
}
: >"${work}/drops"
trees=0
kept=0
added=0
for tree in "${fixtures}"/hex-color/*/ "${work}/guide-page-md/" "${work}/guide-page-mdx/"; do
  name="$(basename "${tree}")"
  case "${tree}" in
    "${fixtures}"/*) repo="${work}/hex-color-${name}" ;;
    *) repo="${tree%/}" ;;
  esac
  [ -d "${repo}/.git" ] || continue
  target="${repo}"
  if [ -f "${fixtures}/hex-color/${name}.folder" ]; then
    target="${repo}/$(cat "${fixtures}/hex-color/${name}.folder")"
  fi
  trees=$((trees + 1))
  findings_of "${baseline}" "${target}" >"${work}/base"
  findings_of "${gate}" "${target}" >"${work}/branch"
  # The guide's own lines move whenever the guide is edited: for its page a
  # finding is the file and the token, and the line is written `-`.
  case "${name}" in
    guide-page-*)
      for side in base branch; do
        sed 's/^\([^ ]*\) [0-9]* /\1 - /' "${work}/${side}" | sort >"${work}/${side}.next"
        mv "${work}/${side}.next" "${work}/${side}"
      done
      ;;
  esac
  comm -23 "${work}/base" "${work}/branch" | sed "s|^|${name} |" >>"${work}/drops"
  kept=$((kept + $(comm -12 "${work}/base" "${work}/branch" | wc -l)))
  added=$((added + $(comm -13 "${work}/base" "${work}/branch" | wc -l)))
done
sort "${work}/drops" >"${work}/drops.sorted"
sed -e '/^#/d' -e 's/ *# .*$//' -e '/^ *$/d' "${allow}" | sort >"${work}/allow.sorted"
echo "hex-color against the 38b76e2 gate, ${trees} trees: ${kept} findings kept, ${added} added, $(wc -l <"${work}/drops.sorted" | tr -d ' ') no longer reported"
sed 's/^/        no longer reported: /' "${work}/drops.sorted"
if [ "${trees}" -lt 20 ] || [ "${kept}" -lt 50 ]; then
  not_ok "hex-color differential: the trees were read" "${trees} trees, ${kept} findings kept"
else
  ok "hex-color differential: ${trees} trees were read, and ${kept} findings are reported by both gates"
fi
if comm -23 "${work}/drops.sorted" "${work}/allow.sorted" >"${work}/diff" && [ ! -s "${work}/diff" ]; then
  ok "hex-color differential: no finding of the 38b76e2 gate is lost outside the stated list"
else
  not_ok "hex-color differential: no finding of the 38b76e2 gate is lost outside the stated list" \
    "lost (tree file line token):" "$(cat "${work}/diff")"
fi
if comm -13 "${work}/drops.sorted" "${work}/allow.sorted" >"${work}/diff" && [ ! -s "${work}/diff" ]; then
  ok "hex-color differential: every line of the stated list is a finding that is no longer reported"
else
  not_ok "hex-color differential: every line of the stated list is a finding that is no longer reported" \
    "listed but not lost:" "$(cat "${work}/diff")"
fi

# --- a lock's commit must be on the canonical default branch -------------------

git_quiet() {
  git -c user.name=style-gate-tests -c user.email=style-gate-tests@example.invalid \
    -c commit.gpgsign=false "$@" >/dev/null
}

# A local canonical repository: `main` holds the fixture stylesheet (commit
# $merged); the branch `unmerged` changes it (commit $unmerged) and was never
# merged.
cg="${work}/canonical-git"
mkdir -p "${cg}/brand"
git -C "${cg}" init -q
git -C "${cg}" symbolic-ref HEAD refs/heads/main
cp "${canonical}" "${cg}/brand/mif-brand.css"
git -C "${cg}" add -A
git_quiet -C "${cg}" commit -q -m "canonical stylesheet"
merged="$(git -C "${cg}" rev-parse HEAD)"
git -C "${cg}" checkout -q -b unmerged
printf ':root { --mif-machine: #ff00ff; }\n' >"${cg}/brand/mif-brand.css"
git -C "${cg}" add -A
git_quiet -C "${cg}" commit -q -m "a change nobody merged"
unmerged="$(git -C "${cg}" rev-parse HEAD)"
cp "${cg}/brand/mif-brand.css" "${work}/unmerged.css"
git -C "${cg}" checkout -q main

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# make_site <dir> <stylesheet> <commit>: a site repository whose copy is the
# stylesheet and whose lock records the commit, with a correct sha256.
make_site() {
  mkdir -p "$1/src/styles"
  cp "$2" "$1/src/styles/mif-brand.css"
  printf '{\n  "source": "modeled-information-format/.github",\n  "path": "brand/mif-brand.css",\n  "commit": "%s",\n  "sha256": "%s"\n}\n' \
    "$3" "$(sha256_of "$2")" >"$1/src/styles/mif-brand.css.lock"
  git -C "$1" init -q
  git -C "$1" add -A -f
}

make_site "${work}/site-merged" "${canonical}" "${merged}"
make_site "${work}/site-unmerged" "${work}/unmerged.css" "${unmerged}"
make_site "${work}/site-unknown" "${canonical}" "0123456789abcdef0123456789abcdef01234567"

gate_env=("STYLE_GATE_CANONICAL_GIT=${cg}")
run_gate "${work}/site-merged" --only brand-css-copy
expect_gate "local clone: a lock that records a merged commit passes" 0 ""

# The copy and the lock agree with each other and with the file at the commit:
# only the commit's place in history is wrong.
gate_env=("STYLE_GATE_CANONICAL_GIT=${cg}")
run_gate "${work}/site-unmerged" --only brand-css-copy
expect_gate "local clone: a lock that records an unmerged commit fails" 1 \
  "::error file=src/styles/mif-brand.css.lock,line=4::brand-css-copy: commit ${unmerged} is not on the default branch (main)"

gate_env=("STYLE_GATE_CANONICAL_GIT=${cg}" "STYLE_GATE_CANONICAL_BRANCH=unmerged")
run_gate "${work}/site-unmerged" --only brand-css-copy
expect_gate "local clone: naming the branch lets an unmerged commit be tried" 0 ""

gate_env=("STYLE_GATE_CANONICAL_GIT=${cg}" "STYLE_GATE_CANONICAL_BRANCH=no-such-branch")
run_gate "${work}/site-merged" --only brand-css-copy
expect_gate "local clone: a named branch that does not exist fails" 1 "cannot verify that commit ${merged}"

gate_env=("STYLE_GATE_CANONICAL_GIT=${cg}")
run_gate "${work}/site-unknown" --only brand-css-copy
expect_gate "local clone: a commit the clone does not hold fails" 1 "cannot verify that commit 0123456789abcdef0123456789abcdef01234567"

# The GitHub API path, with a stand-in curl: it answers the repository, compare
# and contents requests the gate makes, and records every URL asked for.
mkdir -p "${work}/bin"
cat >"${work}/bin/curl" <<'STUB'
#!/usr/bin/env bash
# Stand-in for curl in the style-gate tests. FAKE_COMPARE is the status the
# compare request answers with, or `error` for an HTTP failure.
set -euo pipefail
dest=""
url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) dest="$2"; shift 2 ;;
    -H | --retry) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
echo "${url}" >>"${FAKE_CURL_LOG}"
case "${url}" in
  https://api.github.com/repos/modeled-information-format/.github)
    printf '{\n  "name": ".github",\n  "default_branch": "main"\n}\n' >"${dest}"
    ;;
  https://api.github.com/repos/modeled-information-format/.github/compare/main...*)
    [ "${FAKE_COMPARE}" != "error" ] || exit 22
    # A file's own "status" comes first, as a trap for a careless reader.
    printf '{\n  "files": [{"status": "modified"}],\n  "status": "%s",\n  "ahead_by": 0\n}\n' "${FAKE_COMPARE}" >"${dest}"
    ;;
  https://api.github.com/repos/modeled-information-format/.github/contents/brand/mif-brand.css\?ref=*)
    cp "${FAKE_CANONICAL}" "${dest}"
    ;;
  *)
    exit 22
    ;;
esac
STUB
chmod +x "${work}/bin/curl"

for status in behind identical; do
  : >"${work}/curl.log"
  gate_env=("PATH=${work}/bin:${PATH}" "FAKE_COMPARE=${status}" "FAKE_CANONICAL=${canonical}" "FAKE_CURL_LOG=${work}/curl.log")
  run_gate "${work}/site-merged" --only brand-css-copy
  expect_gate "GitHub API: compare status '${status}' passes" 0 ""
done
for status in ahead diverged; do
  : >"${work}/curl.log"
  gate_env=("PATH=${work}/bin:${PATH}" "FAKE_COMPARE=${status}" "FAKE_CANONICAL=${work}/unmerged.css" "FAKE_CURL_LOG=${work}/curl.log")
  run_gate "${work}/site-unmerged" --only brand-css-copy
  expect_gate "GitHub API: compare status '${status}' fails" 1 \
    "::error file=src/styles/mif-brand.css.lock,line=4::brand-css-copy: commit ${unmerged} is not on the default branch (main)"
  if grep -q '/contents/' "${work}/curl.log"; then
    not_ok "GitHub API: the file at a commit that is '${status}' is never fetched" "$(cat "${work}/curl.log")"
  else
    ok "GitHub API: the file at a commit that is '${status}' is never fetched"
  fi
done
: >"${work}/curl.log"
gate_env=("PATH=${work}/bin:${PATH}" "FAKE_COMPARE=error" "FAKE_CANONICAL=${canonical}" "FAKE_CURL_LOG=${work}/curl.log")
run_gate "${work}/site-merged" --only brand-css-copy
expect_gate "GitHub API: a failed compare request fails the check, it does not pass it" 1 \
  "cannot verify that commit ${merged}"

# --- a stated exception applies to one repository, known by its name -----------

# The mif-rs tree again, this time named by its `origin` remote or by the
# runner, not by the test hook.
errors_tree="${fixtures}/docs-folders/pass-mif-rs-errors"
n=0
# named_run <label> <exit code> <origin url or ''> [NAME=value ...]
named_run() {
  local label="$1" want="$2" url="$3" repo
  shift 3
  n=$((n + 1))
  repo="${work}/named-${n}"
  prepare "${errors_tree}" "${repo}"
  [ -z "${url}" ] || git -C "${repo}" remote add origin "${url}"
  gate_env=("STYLE_GATE_CANONICAL_FILE=${canonical}" "$@")
  run_gate "${repo}" --only docs-folders
  if [ "${want}" -eq 0 ]; then
    expect_gate "${label}" 0 ""
  else
    expect_gate "${label}" 1 "docs-folders: folder docs/references/ must be named reference"
  fi
}

named_run "origin, https with .git: the exception applies" 0 "https://github.com/modeled-information-format/mif-rs.git"
named_run "origin, https without .git: the exception applies" 0 "https://github.com/modeled-information-format/mif-rs"
named_run "origin, ssh short form: the exception applies" 0 "git@github.com:modeled-information-format/mif-rs.git"
named_run "origin, ssh host alias: the exception applies" 0 "git@github.com-zircote:modeled-information-format/mif-rs.git"
named_run "origin, ssh URL form: the exception applies" 0 "ssh://git@github.com/modeled-information-format/mif-rs.git"
named_run "GITHUB_REPOSITORY names mif-rs: the exception applies" 0 "" "GITHUB_REPOSITORY=modeled-information-format/mif-rs" "GITHUB_ACTIONS=true"
named_run "no origin and no name: the repository is unknown, no exception" 1 ""
named_run "origin is another owner's mif-rs: no exception" 1 "git@github.com:example-org/mif-rs.git"
named_run "origin is another repository of the org: no exception" 1 "https://github.com/modeled-information-format/mif-release.git"
named_run "origin is mif-rs on another host: no exception" 1 "https://example.org/modeled-information-format/mif-rs.git"
named_run "origin host only starts with github.com: no exception" 1 "https://github.com.example.org/modeled-information-format/mif-rs.git"
named_run "origin path has a third part: no exception" 1 "https://github.com/x/modeled-information-format/mif-rs.git"
named_run "in CI the runner's name wins over origin" 1 "https://github.com/modeled-information-format/mif-rs.git" "GITHUB_REPOSITORY=example-org/fork" "GITHUB_ACTIONS=true"
named_run "in CI the test hook is not read" 1 "" "GITHUB_REPOSITORY=example-org/fork" "GITHUB_ACTIONS=true" "STYLE_GATE_REPOSITORY=modeled-information-format/mif-rs"

# --- the scripts inside brand-sync.yml ------------------------------------------

echo
if bash "${here}/workflow-tests.sh"; then
  ok "workflow-tests.sh"
else
  not_ok "workflow-tests.sh" "see its output above"
fi

# --- the style guide page builder, and the script inside pin-check.yml ---------

for suite in style-guide-page-tests.sh pin-check-tests.sh; do
  echo
  if bash "${here}/${suite}"; then
    ok "${suite}"
  else
    not_ok "${suite}" "see its output above"
  fi
done

echo
echo "${passed} passed, ${failed} failed"
[ "${failed}" -eq 0 ]
