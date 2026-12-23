#!/usr/bin/env bash
# Tests for brand/style-gate.sh.
#
# brand/tests/fixtures/<rule-id>/ holds tiny invented repository trees:
#
#   pass*/          the gate must exit 0 on it
#   fail*/          the gate must exit 1 on it, and report exactly the
#                   findings listed in the file fail*.expect beside it
#   fail*.expect    one finding per line: `<file> <line>`
#   setup.sh        (optional, inside a tree) run in the copied tree, then
#                   removed; it makes build-output folders that are not stored
#
# Each tree is copied to a temporary folder and made a git repository there,
# because the gate reads only git-tracked files. Nothing is fetched: the
# brand-css-copy fixtures compare against fixtures/brand-css-copy/canonical.css
# through STYLE_GATE_CANONICAL_FILE.
#
# Usage: bash brand/tests/run.sh

set -euo pipefail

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
# goes to ${work}/out and the exit code to the variable `code`.
run_gate() {
  local repo="$1"
  shift
  code=0
  env -u GITHUB_REPOSITORY -u GH_TOKEN -u GITHUB_TOKEN -u STYLE_GATE_CANONICAL_GIT \
    -u STYLE_GATE_BANNED_WORDS STYLE_GATE_CANONICAL_FILE="${canonical}" \
    bash "${gate}" "$@" "${repo}" >"${work}/out" 2>&1 || code=$?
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
    run_gate "${repo}" --only "${rule}"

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

echo
echo "${passed} passed, ${failed} failed"
[ "${failed}" -eq 0 ]
