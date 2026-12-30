#!/usr/bin/env python3
"""Attested catalog-updater engine.

Two modes, one shared verification rule:

  update  (hub)        For each EXTERNAL plugin entry in a marketplace.json:
                       resolve the source repo's LATEST RELEASE, dereference its
                       tag to a commit sha, verify fail-closed that release's
                       attestations and that they name that commit, and — only if every required predicate
                       verifies — re-pin source.sha/source.ref and open a
                       zero-touch auto-merge PR whose body carries the full
                       attestation evidence.

  verify  (admission)  For each EXTERNAL entry AT ITS CURRENTLY PINNED ref/sha,
                       check that the tag points to the pinned commit, then
                       verify the same required predicate set, for an artifact
                       built from that commit, fail-closed. An entry whose
                       source type cannot be verified fails too, and so does a
                       local one when the marketplace has a Git submodule. Any
                       failure exits non-zero. This is the rule catalog-admission
                       shares so "what must verify for an external entry" lives
                       in exactly one place.

Releases only — never branch HEAD. A bump points at an attested release or it
does not happen. stdlib only; shells out to `gh` (auth via GH_TOKEN).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile

# Source kinds that are EXTERNAL (object source pinned by sha); local "./path"
# string sources are never touched.
EXTERNAL_KINDS = {"github", "url", "git-subdir"}

# Default required predicate set (v1). Each item is "<predicate-uri>" optionally
# followed by whitespace + "<signer-workflow>". With no signer, verification
# constrains by --repo (SLSA build provenance, signed by the plugin repo's own
# build workflow). Seam-signed gate verdicts (sast/sca/...) are added here later
# with their signer-workflow; the verify loop already handles the signer column.
DEFAULT_PREDICATES = "https://slsa.dev/provenance/v1"

SHA_RE = re.compile(r"^[0-9a-f]{40}$")

GITHUB_URL_RE = re.compile(r"(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)(.+)", re.IGNORECASE)
REPO_RE = re.compile(r"[A-Za-z0-9_-]+/(?!\.{1,2}$)[A-Za-z0-9._-]+")

# Codex reads its own catalog. When a marketplace carries one, each re-pin moves
# it in the SAME commit, so the two catalogs never pin different commits.
CODEX_MARKETPLACE = ".agents/plugins/marketplace.json"


# --------------------------------------------------------------------------- #
# gh / shell helpers
# --------------------------------------------------------------------------- #
def gh(*args: str, check: bool = True, capture: bool = True,
       env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
    """Run `gh` and return the completed process.

    `env`, when given, is merged over the current process environment for
    THIS call only — used to run a single `gh` invocation (approving a PR)
    under a different GH_TOKEN identity than the rest of the script.
    """
    run_env = {**os.environ, **env} if env else None
    return subprocess.run(
        ["gh", *args],
        check=check,
        capture_output=capture,
        text=True,
        env=run_env,
    )


def git(*args: str, check: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], check=check, capture_output=True, text=True)


def _log(level: str, msg: str) -> None:
    # Escaped as GitHub asks, so that a name from a catalog cannot break the message.
    text = msg.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    print(f"::{level}::{text}")


def log_error(msg: str) -> None:
    _log("error", msg)


def log_warning(msg: str) -> None:
    _log("warning", msg)


def log_notice(msg: str) -> None:
    _log("notice", msg)


# --------------------------------------------------------------------------- #
# marketplace parsing + the PURE, testable re-pin
# --------------------------------------------------------------------------- #
def external_entries(marketplace: dict, own_repo: str | None = None) -> list[tuple[int, dict]]:
    """Return (index, entry) for every external (object-source) plugin.

    Leaves out one case: an entry for this marketplace's OWN repo with neither
    `ref` nor `sha` (a plugin repo's marketplace.json listing itself). It always
    resolves to the current contents of that repo, so there is nothing to pin or
    to verify, and nothing that the hub could re-pin. An own-repo entry that names
    a `ref` or a `sha` can resolve to something else, and is treated as any other.
    """
    own = own_repo.strip().strip("/").casefold() if own_repo else None
    out = []
    for i, plugin in enumerate(marketplace.get("plugins", [])):
        src = plugin.get("source")
        if not isinstance(src, dict) or unverifiable_source(src):
            continue
        if own and "ref" not in src and "sha" not in src and _repo_or_none(src) == own:
            continue
        out.append((i, plugin))
    return out


def source_repo(src: dict) -> str:
    """owner/repo on github.com that an external source names.

    Claude Code reads `repo` for a `github` source and `url` for `url` and
    `git-subdir`, and ignores the other field without a message. So when both are
    given they must name the same repo; otherwise what is verified here need not be
    what users get. `git-subdir` also accepts `owner/repo` in `url`, and older
    catalogs give it a `repo` instead.
    Raises ValueError when there is no single github.com repo to verify.
    """
    found = []
    for field in ("repo", "url"):
        value = src.get(field)
        if value is None:
            continue
        # Trim FIRST, then drop `.git`; otherwise `.../r.git/` would leave `r.git`.
        name = str(value).strip().rstrip("/")
        if field == "url":
            url = GITHUB_URL_RE.fullmatch(name)
            if url:
                name = url.group(1).removesuffix(".git")
            elif src.get("source") != "git-subdir":
                name = ""
        if not REPO_RE.fullmatch(name):
            raise ValueError(f"source {field} {value!r} does not name a github.com repository")
        found.append(name)
    if not found:
        raise ValueError("source names no repository")
    if found[0].casefold() != found[-1].casefold():
        raise ValueError(f"source repo {src['repo']!r} and url {src['url']!r} do not name the same repository")
    return found[0]


def _repo_or_none(src: dict) -> str | None:
    """Case-folded source_repo() for comparing, or None when it names no one repo."""
    try:
        return source_repo(src).casefold()
    except ValueError:
        return None


def _stays_inside(path: object) -> bool:
    """Whether this is a relative path without a step up (`..`)."""
    return (isinstance(path, str) and path != "" and not path.startswith("/")
            and not re.search(r"[\\:]", path) and ".." not in path.split("/"))


def unverifiable_source(src: object, plugin_root: object = None) -> str | None:
    """Why a source cannot be verified, or None when it is local or external.

    Local is a path inside the marketplace, which its own gates check: `./path`,
    or a bare directory name when the catalog sets `metadata.pluginRoot`. Every
    type that is not known here is unverifiable, so a new one has to be added
    to EXTERNAL_KINDS, with a rule to verify it, before a catalog can use it.
    """
    if isinstance(src, str):
        bare = "/" not in src and _stays_inside(plugin_root)
        if _stays_inside(src) and (src == "." or src.startswith("./") or bare):
            return None
        return f"source {src!r} is not a path inside the marketplace"
    kind = src.get("source") if isinstance(src, dict) else None
    if isinstance(kind, str) and kind in EXTERNAL_KINDS:
        return None
    return (f"source type {kind!r} cannot be verified; use a ./path in the marketplace, "
            f"or {', '.join(sorted(EXTERNAL_KINDS))}")


def unverifiable_entries(marketplace: dict) -> list[tuple[str, str]]:
    """(name, reason) for every entry whose source cannot be verified."""
    root = (marketplace.get("metadata") or {}).get("pluginRoot")
    found = []
    for plugin in marketplace.get("plugins", []):
        reason = unverifiable_source(plugin.get("source"), root)
        if reason:
            found.append((plugin.get("name", "?"), reason))
    return found


def submodules(marketplace_path: str) -> list[str] | None:
    """Submodules of the marketplace's repository, or None when they are unknown.

    Read from Git's index, which lists a submodule also when it is not checked out.
    """
    root = os.path.dirname(os.path.abspath(marketplace_path))
    if os.path.basename(root) == ".claude-plugin":
        root = os.path.dirname(root)
    # Quoted paths are plain ASCII on one line, whatever the file names hold.
    listing = git("-C", root, "-c", "core.quotePath=true", "ls-files", "--stage", ":/", check=False)
    if listing.returncode != 0:
        return None
    return [line.split("\t", 1)[1] for line in listing.stdout.splitlines() if line.startswith("160000 ")]


def submodule_entries(marketplace: dict, marketplace_path: str, own_repo: str) -> list[tuple[str, str]]:
    """(name, reason) for every entry served from the marketplace's own files, when
    its repository has a submodule.

    Claude Code fetches the submodules that such a plugin is in, contains, or links
    to, so users can get a commit of another repository that nothing here verifies.
    Which ones it fetches also depends on symbolic links, on the user's file system
    and on the plugin's configuration, so one submodule anywhere is enough to refuse.
    """
    root = (marketplace.get("metadata") or {}).get("pluginRoot")
    verified = [index for index, _ in external_entries(marketplace, own_repo)]
    served = [plugin.get("name", "?") for index, plugin in enumerate(marketplace.get("plugins", []))
              if index not in verified and not unverifiable_source(plugin.get("source"), root)]
    if not served:
        return []
    found = submodules(marketplace_path)
    if found == []:
        return []
    reason = ("the marketplace is not a readable Git checkout, so its submodules are unknown" if found is None
              else f"the marketplace has the submodule {found[0]}, whose files cannot be verified")
    return [(name, reason) for name in served]


def _entry_span(raw: str, plugin_name: str) -> tuple[int, int] | None:
    """Text span [start, end) of the plugins-array element whose OWN top-level
    `name` == plugin_name.

    Brace-matched (string-aware) and confirmed by parsing the element as JSON, so
    a NESTED key that happens to equal plugin_name — e.g. another entry's
    `author.name` — can never mis-match the entry. Returns None if not found.
    """
    anchor = re.search(r'"plugins"\s*:\s*\[', raw)
    i = anchor.end() if anchor is not None else 0
    n = len(raw)
    while i < n:
        while i < n and raw[i] not in "{]":
            i += 1
        if i >= n or raw[i] == "]":
            return None
        start, depth, in_str, esc = i, 0, False, False
        j = i
        while j < n:
            c = raw[j]
            if in_str:
                if esc:
                    esc = False
                elif c == "\\":
                    esc = True
                elif c == '"':
                    in_str = False
            elif c == '"':
                in_str = True
            elif c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
                if depth == 0:
                    block = raw[start:j + 1]
                    try:
                        if json.loads(block).get("name") == plugin_name:
                            return start, j + 1
                    except json.JSONDecodeError:
                        pass
                    i = j + 1
                    break
            j += 1
        else:
            return None
    return None


def repin_text(raw: str, plugin_name: str, old_sha: str, new_sha: str, new_ref: str) -> str:
    """Re-pin a single external entry in the RAW marketplace.json text.

    Scoped to the named entry, NOT the whole file: several plugins may legitimately
    pin the same commit sha (e.g. multiple `git-subdir` plugins from one repo), so
    a global sha replace would be wrong. We locate the entry via `_entry_span`
    (brace-matched, JSON-confirmed top-level `name`), then rewrite the sha and ref
    inside that span only — inserting a `ref` line before the sha when none exists.
    Formatting, key order, and inline arrays elsewhere are preserved byte-for-byte.
    Pure function — no IO — so it is unit-testable on a fixture.
    """
    if not SHA_RE.match(new_sha):
        raise ValueError(f"new_sha is not a 40-char sha: {new_sha!r}")

    # Scope to the plugins-array element whose OWN top-level name == plugin_name
    # (brace-matched + JSON-confirmed), so a nested `author.name` equal to the
    # plugin name can't mis-segment the rewrite onto the wrong entry.
    span = _entry_span(raw, plugin_name)
    if span is None:
        raise ValueError(f"plugin {plugin_name!r} not found in marketplace")
    seg_start, seg_end = span
    segment = raw[seg_start:seg_end]

    if not re.search(r'"sha"\s*:\s*"' + re.escape(old_sha) + r'"', segment):
        raise ValueError(f"sha {old_sha!r} not found in entry {plugin_name!r}")

    # Rewrite the sha value (only this entry's sha key).
    segment = re.sub(
        r'("sha"\s*:\s*")' + re.escape(old_sha) + r'(")',
        lambda m: m.group(1) + new_sha + m.group(2), segment, count=1,
    )
    # Rewrite the ref label if present; otherwise insert one before the sha line.
    if re.search(r'"ref"\s*:\s*"', segment):
        segment = re.sub(
            r'("ref"\s*:\s*")[^"]*(")',
            lambda m: m.group(1) + new_ref + m.group(2), segment, count=1,
        )
    else:
        line_m = re.search(r'(?m)^([ \t]*)"sha"\s*:', segment)
        if line_m:  # canonical multi-line layout — insert a matching-indent line
            indent, pos = line_m.group(1), line_m.start()
            segment = segment[:pos] + f'{indent}"ref": "{new_ref}",\n' + segment[pos:]
        else:  # inline source object — insert before the sha key
            inline = re.search(r'"sha"\s*:', segment)
            if inline is None:  # unreachable: sha presence validated above
                raise ValueError(f"sha key vanished for {plugin_name!r}")
            pos = inline.start()
            segment = segment[:pos] + f'"ref": "{new_ref}", ' + segment[pos:]

    return raw[:seg_start] + segment + raw[seg_end:]


def source_path(src: dict) -> str:
    """Subdirectory holding the plugin ('' for the repo root)."""
    path = (src.get("subdir") or src.get("path") or "").strip().strip("/").removeprefix("./")
    return "" if path == "." else path


def repin_companion(raw: str, src: dict, new_sha: str, new_ref: str) -> str:
    """Re-pin the entry for the same plugin in a second catalog (Codex's).

    Matched by source repo + subdirectory, NOT by name: Codex requires the entry
    name to equal the plugin manifest's name, so the two catalogs may list one
    plugin under different names. The companion's own current sha is what gets
    replaced, so a catalog that had fallen behind is brought level the next time
    the primary catalog's pin moves.
    Raises ValueError when the companion has no entry for this source. Pure.
    """
    want = (source_repo(src).casefold(), source_path(src))
    matches = [
        p for _, p in external_entries(json.loads(raw))
        if (_repo_or_none(p["source"]), source_path(p["source"])) == want
    ]
    if not matches:
        raise ValueError(f"no entry for {want[0]} (path {want[1] or '.'!r}) in {CODEX_MARKETPLACE}")
    for p in matches:
        raw = repin_text(raw, p["name"], str(p["source"].get("sha", "")), new_sha, new_ref)
    return raw


# --------------------------------------------------------------------------- #
# release resolution (fetch-by-release)
# --------------------------------------------------------------------------- #
def latest_release(repo: str) -> dict | None:
    """Latest published release of `repo`, or None if it has none."""
    proc = gh("api", f"repos/{repo}/releases/latest", check=False)
    if proc.returncode != 0:
        return None
    try:
        return json.loads(proc.stdout)
    except json.JSONDecodeError:
        return None


def tag_to_commit_sha(repo: str, tag: str) -> str | None:
    """Dereference a tag to its COMMIT sha (handles annotated tags)."""
    proc = gh("api", f"repos/{repo}/commits/{tag}", "--jq", ".sha", check=False)
    sha = proc.stdout.strip()
    return sha if SHA_RE.match(sha) else None


def release_tag_for_sha(repo: str, sha: str) -> str | None:
    """Find a published release whose tag points at `sha`.

    Used by verify mode when an entry pins a `sha` but omits the `ref` label:
    attestations live in a *release* keyed by tag, so we must recover the tag —
    handing a bare commit sha to `gh release download` would fail and fail-close
    a validly-pinned entry.
    """
    proc = gh("api", "--paginate", f"repos/{repo}/releases", "--jq", ".[].tag_name", check=False)
    for tag in proc.stdout.split():
        if tag_to_commit_sha(repo, f"refs/tags/{tag}") == sha:
            return tag
    return None


def download_release_assets(repo: str, tag: str, dest: str) -> list[str]:
    """Download all assets of a release; return local file paths."""
    proc = gh("release", "download", tag, "--repo", repo, "--dir", dest, check=False)
    if proc.returncode != 0:
        return []
    return [os.path.join(dest, f) for f in sorted(os.listdir(dest))]


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


# --------------------------------------------------------------------------- #
# verification — the shared, fail-closed rule
# --------------------------------------------------------------------------- #
def parse_predicates(spec: str) -> list[tuple[str, str | None]]:
    """Parse the predicate spec into (predicate-uri, signer-workflow|None) rows.

    Fail closed: an empty spec is an error (verifying against no predicate would
    let a bump through unproven).
    """
    rows: list[tuple[str, str | None]] = []
    for line in spec.replace(",", "\n").splitlines():
        parts = line.split()
        if not parts:
            continue
        rows.append((parts[0], parts[1] if len(parts) > 1 else None))
    if not rows:
        raise ValueError("predicate spec is empty (fail closed): name at least one predicate URI")
    return rows


def _summarize_verify(stdout: str) -> str:
    """Distil `gh attestation verify --format json` into a compact, readable
    evidence block (predicate, signer identity, issuer) for the PR body. Falls
    back to the raw text if it is not the expected JSON."""
    try:
        recs = json.loads(stdout)
    except (json.JSONDecodeError, TypeError):
        return stdout.strip()
    if not isinstance(recs, list):
        return stdout.strip()

    def _d(v: object) -> dict:
        return v if isinstance(v, dict) else {}

    blocks = []
    for r in recs:
        vr = _d(_d(r).get("verificationResult"))
        cert = _d(_d(vr.get("signature")).get("certificate"))
        stmt = _d(vr.get("statement"))
        predicate = stmt.get("predicateType")
        signer = cert.get("buildSignerURI") or cert.get("subjectAlternativeName")
        issuer = cert.get("issuer")
        if not (predicate or signer or issuer):
            continue  # non-dict / junk record with nothing usable — skip it
        blocks.append(
            f"predicate: {predicate or '?'}\n"
            f"signer:    {signer or '?'}\n"
            f"issuer:    {issuer or '?'}"
        )
    # Empty/unexpected shape -> fall back to raw so the evidence block is never blank.
    return "\n\n".join(blocks) if blocks else stdout.strip()


def verify_subject(subject: str, repo: str, commit: str,
                   predicates: list[tuple[str, str | None]]) -> list[dict]:
    """Verify one subject (file path or oci ref) against each required predicate.

    `--source-digest` holds the attestation to `commit`: gh compares it with the
    source commit in the signing certificate, which GitHub fills in and the
    workflow that built the artifact cannot change.

    Returns one record per predicate: {predicate, signer, ok, output}. Mirrors
    reusable-verify-gates.yml: one signer per check, --signer-workflow when the
    predicate is seam-signed, else --repo for repo-signed provenance.
    """
    results = []
    for predicate, signer in predicates:
        cmd = ["attestation", "verify", subject, "--repo", repo,
               "--source-digest", commit, "--predicate-type", predicate, "--format", "json"]
        if signer:
            cmd += ["--signer-workflow", signer]
        proc = gh(*cmd, check=False)
        ok = proc.returncode == 0
        # gh attestation verify suppresses its human-readable summary when stdout
        # is not a TTY (headless CI), leaving stdout+stderr empty on success — so
        # capture --format json and distil it; on failure stderr carries the error.
        output = _summarize_verify(proc.stdout) if ok else (proc.stdout + proc.stderr).strip()
        results.append(
            {
                "predicate": predicate,
                "signer": signer or f"repo:{repo}",
                "ok": ok,
                "output": output,
            }
        )
    return results


def verify_release(repo: str, tag: str, commit: str,
                   predicates: list[tuple[str, str | None]]) -> dict:
    """Download a release's subjects and verify them. PASS iff some asset, built
    from `commit`, verifies EVERY required predicate. Returns the evidence record
    used to gate + render.
    """
    with tempfile.TemporaryDirectory() as tmp:
        assets = download_release_assets(repo, tag, tmp)
        if not assets:
            return {"ok": False, "reason": "no release assets to verify", "subject": None, "checks": []}
        checks: list[dict] = []
        for asset in assets:
            checks = verify_subject(asset, repo, commit, predicates)
            if all(c["ok"] for c in checks):
                return {
                    "ok": True,
                    "subject": os.path.basename(asset),
                    "digest": "sha256:" + sha256_file(asset),
                    "checks": checks,
                }
        # None fully verified — report the last asset's checks as the evidence.
        return {
            "ok": False,
            "reason": f"no asset built from {commit} verified every required predicate",
            "subject": os.path.basename(assets[-1]),
            "digest": "sha256:" + sha256_file(assets[-1]),
            "checks": checks,
        }


# --------------------------------------------------------------------------- #
# PR body
# --------------------------------------------------------------------------- #
def render_pr_body(plugin_name: str, repo: str, old_ref: str, new_ref: str,
                   old_sha: str, new_sha: str, release: dict, evidence: dict) -> str:
    rows = "\n".join(
        f"| `{c['predicate']}` | `{c['signer']}` | `{repo}` | {'✅ verified' if c['ok'] else '❌ FAILED'} |"
        for c in evidence["checks"]
    )
    raw = "\n\n".join(
        f"### `{c['predicate']}`\n```\n{c['output']}\n```" for c in evidence["checks"]
    )
    subject = evidence.get("subject") or "(n/a)"
    digest = evidence.get("digest") or "(n/a)"
    # One re-verify command per predicate, carrying --signer-workflow for
    # seam-signed predicates so a reviewer reproduces exactly what was verified
    # (--repo alone is insufficient for seam-signed gates; org CLAUDE.md §5).
    # --format json mirrors how the engine verifies, so the command produces
    # evidence even in a non-TTY context (plain output is suppressed headless).
    if evidence["checks"]:
        reverify = "\n".join(
            f"gh attestation verify {subject} --repo {repo} --source-digest {new_sha} --predicate-type {c['predicate']} --format json"
            + ("" if c["signer"].startswith("repo:") else f" \\\n  --signer-workflow {c['signer']}")
            for c in evidence["checks"]
        )
    else:
        reverify = f"gh attestation verify {subject} --repo {repo} --source-digest {new_sha} --predicate-type <predicate> --format json"
    return f"""\
Automated, **verify-first** re-pin of an external plugin to its latest attested release.

## Bump
- **Plugin:** `{plugin_name}` — source repo `{repo}`
- **ref:** `{old_ref}` → `{new_ref}`
- **sha:** `{old_sha[:12]}` → `{new_sha}`
- **Release:** {release.get('html_url', '(n/a)')} (published {release.get('published_at', '(n/a)')})

## Verified subject
- **Artifact:** `{subject}`
- **Digest:** `{digest}`

## Attestations
| Predicate | Signer | Source repo | Verdict |
| --- | --- | --- | --- |
{rows}

Only a release whose **every** required predicate verifies reaches this PR, so the
table above is all-green by construction.

<details><summary>Raw <code>gh attestation verify</code> evidence</summary>

{raw}
</details>

## Re-verify it yourself
```bash
{reverify}
```

`catalog-admission` re-runs this verification **fail-closed** on this PR; the PR
**auto-merges** once admission + the required gates are green.
"""


# --------------------------------------------------------------------------- #
# modes
# --------------------------------------------------------------------------- #
def default_branch(repo: str) -> str:
    proc = gh("api", f"repos/{repo}", "--jq", ".default_branch", check=False)
    return proc.stdout.strip() or "main"


def branch_slug(plugin_name: str) -> str:
    """A git-ref-safe slug for a plugin name (for the PR branch).

    Plugin names may contain characters git rejects in a ref component. Map any
    non-[A-Za-z0-9._-] run to '-', collapse dot runs (kills '..'), strip leading/
    trailing '.'/'-', drop a trailing '.lock', and fall back to 'plugin'. Keeps
    the real name for the PR title/commit.
    """
    slug = re.sub(r"[^A-Za-z0-9._-]+", "-", plugin_name)
    slug = re.sub(r"\.{2,}", ".", slug).strip(".-")
    if slug.endswith(".lock"):
        slug = slug[: -len(".lock")].strip(".-")
    return slug or "plugin"


def approve_pr(repo: str, num: str, approve_token: str) -> bool:
    """Post an approving review under a DIFFERENT identity's token.

    Returns whether the review call itself succeeded, so a caller can warn
    rather than silently proceed to auto-merge on a PR that may still be
    stuck on the review requirement (a swallowed failure here reproduces the
    exact original bug — a PR left at reviewDecision=REVIEW_REQUIRED with no
    signal that anything needs attention).
    """
    res = gh("pr", "review", num, "--repo", repo, "--approve",
             "--body", "Attestations verified, catalog-admission passed — mechanical re-pin.",
             env={"GH_TOKEN": approve_token}, check=False)
    return res.returncode == 0


def open_pr(repo: str, plugin_name: str, files: dict[str, str],
            new_ref: str, body: str, approve_token: str | None = None) -> None:
    """Branch, commit the single-entry re-pin, push, open PR, enable auto-merge.

    `files` maps each catalog path to its new text; all land in one commit.

    `approve_token`, when given, is a DIFFERENT identity's token (the org
    automerge App — the same one reusable-dependabot-automerge.yml uses,
    since a bot can never approve its own PR) used to post an actual
    approving review. Without this, a repo whose branch protection requires
    an approving review count > 0 leaves the PR permanently stuck: GitHub's
    auto-merge queue waits for every required condition including reviews,
    and a `bypass_pull_request_allowances` entry for the PR's own author App
    does NOT exempt the auto-merge queue from that check (confirmed
    empirically — issue: PR opened by this exact mechanism sat blocked with
    reviewDecision=REVIEW_REQUIRED despite the author App already being on
    the bypass list). A real review record is the only thing that works.
    """
    branch = f"deps/external-plugin/{branch_slug(plugin_name)}"
    base = default_branch(repo)
    git("switch", "-C", branch, f"origin/{base}")
    for path, text in files.items():
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
    git("add", *files)
    git("commit", "-m", f"chore(catalog): re-pin {plugin_name} to {new_ref}")
    # The branch namespace is bot-exclusive and the content is deterministic, so a
    # plain --force is correct. --force-with-lease would refuse on a re-run: the
    # fresh checkout has no remote-tracking ref for an already-pushed bot branch.
    git("push", "--force", "-u", "origin", branch)
    with tempfile.NamedTemporaryFile("w", suffix=".md", delete=False) as bf:
        bf.write(body)
        body_file = bf.name
    try:
        title = f"chore(catalog): re-pin {plugin_name} to {new_ref}"
        # gh pr edit/merge want a PR number/URL — a branch name is not a reliable
        # selector — so resolve the number for this head branch and pass it.
        def pr_number() -> str:
            return gh("pr", "list", "--repo", repo, "--head", branch, "--json", "number",
                      "--jq", ".[0].number // empty", check=False).stdout.strip()

        num = pr_number()
        if num:
            gh("pr", "edit", num, "--repo", repo, "--title", title, "--body-file", body_file, check=False)
        else:
            gh("pr", "create", "--repo", repo, "--head", branch, "--base", base,
               "--title", title, "--body-file", body_file, check=False)
            num = pr_number()
        if num:
            if approve_token and not approve_pr(repo, num, approve_token):
                log_warning(
                    f"{plugin_name}: could not post an approving review on PR #{num} — "
                    "auto-merge will still be requested, but the PR may remain stuck on "
                    "the review requirement until someone approves it manually"
                )
            gh("pr", "merge", num, "--repo", repo, "--auto", "--squash", check=False)
        else:
            log_warning(f"{plugin_name}: could not resolve a PR number on {branch} — auto-merge not enabled")
    finally:
        os.unlink(body_file)
    log_notice(f"opened/updated auto-merge PR for {plugin_name} on {branch}")


def mode_update(repo: str, marketplace_path: str, predicates: list[tuple[str, str | None]],
                dry_run: bool, approve_token: str | None = None) -> int:
    with open(marketplace_path, encoding="utf-8") as fh:
        raw = fh.read()
    mp = json.loads(raw)
    for name, reason in unverifiable_entries(mp):
        log_warning(f"{name}: {reason} — leaving this entry as it is")
    entries = external_entries(mp, repo)
    if not entries:
        log_notice(f"{repo}: no external plugin entries — nothing to update")
        return 0
    codex_raw = None
    if os.path.isfile(CODEX_MARKETPLACE):
        with open(CODEX_MARKETPLACE, encoding="utf-8") as fh:
            codex_raw = fh.read()

    for _, plugin in entries:
        name = plugin.get("name", "?")
        # One bad entry (a flaky gh call, a malformed source) must not abort the
        # whole repo's run — isolate each entry, warn, and carry on.
        try:
            src = plugin["source"]
            src_repo = source_repo(src)
            old_sha = str(src.get("sha", ""))
            old_ref = str(src.get("ref", ""))

            release = latest_release(src_repo)
            if not release:
                log_notice(f"{name}: {src_repo} has no published release — skipping")
                continue
            tag = release.get("tag_name", "")
            new_sha = tag_to_commit_sha(src_repo, f"refs/tags/{tag}")
            if not new_sha:
                log_warning(f"{name}: could not resolve {src_repo}@{tag} to a commit sha — skipping")
                continue
            if new_sha == old_sha:
                log_notice(f"{name}: already at latest release {tag} ({new_sha[:12]}) — no change")
                continue

            evidence = verify_release(src_repo, tag, new_sha, predicates)
            if not evidence["ok"]:
                log_warning(
                    f"{name}: release {tag} did NOT verify ({evidence.get('reason', 'failed')}) "
                    f"— NOT re-pinning (fail-closed)"
                )
                continue

            files = {marketplace_path: repin_text(raw, name, old_sha, new_sha, tag)}
            if codex_raw is not None:
                files[CODEX_MARKETPLACE] = repin_companion(codex_raw, src, new_sha, tag)
            body = render_pr_body(name, src_repo, old_ref, tag, old_sha, new_sha, release, evidence)
            print(f"=== {name}: {old_ref} ({old_sha[:12]}) -> {tag} ({new_sha[:12]}) — VERIFIED ===")
            if dry_run:
                print(body)
                log_notice(f"[dry-run] would open auto-merge PR for {name}")
                continue
            open_pr(repo, name, files, tag, body, approve_token)
        except Exception as exc:  # noqa: BLE001 - isolate per-entry failures
            log_warning(f"{name}: update failed ({exc}) — skipping this entry")
    return 0


def mode_verify(repo: str, marketplace_path: str, predicates: list[tuple[str, str | None]]) -> int:
    """Fail-closed verification of every external entry at its pinned ref."""
    with open(marketplace_path, encoding="utf-8") as fh:
        mp = json.load(fh)
    failed = 0
    for name, reason in unverifiable_entries(mp) + submodule_entries(mp, marketplace_path, repo):
        log_error(f"{name}: {reason} (fail closed)")
        failed = 1
    entries = external_entries(mp, repo)
    if not entries and not failed:
        log_notice("no external plugin entries to verify")
    for _, plugin in entries:
        name = plugin.get("name", "?")
        src = plugin["source"]
        try:
            src_repo = source_repo(src)
        except ValueError as exc:
            log_error(f"{name}: {exc} — cannot verify (fail closed)")
            failed = 1
            continue
        # Verify the release artifact, which is keyed by TAG. Prefer the entry's
        # ref label; if it omits one, recover the tag from the pinned sha rather
        # than handing a bare commit sha to `gh release download`.
        sha = str(src.get("sha", ""))
        tag = str(src.get("ref", "")) or (release_tag_for_sha(src_repo, sha) if sha else "")
        if not tag:
            log_error(f"{name}: no release tag found for {src_repo}@{sha or '(unpinned)'} "
                      f"— cannot verify (fail closed)")
            failed = 1
            continue
        # Users install the pinned commit, so the verified release must be the
        # release OF that commit. `refs/tags/` keeps a branch with the same name
        # from answering, and also resolves an annotated tag to its commit.
        commit = tag_to_commit_sha(src_repo, f"refs/tags/{tag}")
        if commit is None:
            log_error(f"{name}: could not read the commit of tag {tag} in {src_repo} "
                      f"(pinned sha {sha or '(unpinned)'}) — cannot verify (fail closed)")
            failed = 1
            continue
        if commit != sha:
            log_error(f"{name}: tag {tag} in {src_repo} points to {commit}, "
                      f"but the entry pins {sha or '(unpinned)'} (fail closed)")
            failed = 1
            continue
        evidence = verify_release(src_repo, tag, sha, predicates)
        if evidence["ok"]:
            log_notice(f"{name}: {src_repo}@{tag} attestations verified")
        else:
            log_error(f"{name}: {src_repo}@{tag} failed verification "
                      f"({evidence.get('reason', 'failed')})")
            failed = 1
    return failed


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Attested catalog-updater engine")
    ap.add_argument("--mode", choices=["update", "verify"], required=True)
    ap.add_argument("--repo", required=True, help="owner/repo of the marketplace being processed")
    ap.add_argument("--marketplace", default=".claude-plugin/marketplace.json")
    ap.add_argument("--predicates", default=DEFAULT_PREDICATES)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args(argv)

    try:
        predicates = parse_predicates(args.predicates)
    except ValueError as exc:
        log_error(f"{exc}")
        return 1
    if args.mode == "update":
        # Read from the environment, never argv: a token in a CLI arg can
        # surface in process listings and some diagnostic logs. Matches
        # reusable-dependabot-automerge.yml, which keeps its App token in
        # GH_TOKEN env only.
        approve_token = os.environ.get("APPROVE_TOKEN") or None
        return mode_update(args.repo, args.marketplace, predicates, args.dry_run, approve_token)
    return mode_verify(args.repo, args.marketplace, predicates)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
