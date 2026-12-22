# Dependabot Auto-Merge Runbook — Hands-Off Dependency Updates

This runbook defines how every `modeled-information-format` repo **merges
Dependabot updates without a person** once their required checks are green, and
how to roll the mechanism out to a repo. A patch or minor bump, a SHA re-pin of
an org reusable workflow, or an image digest bump that passes CI merges itself.
Major bumps stay manual.

## Why it's needed

Passing Dependabot PRs do **not** merge on their own. Five things block them,
and all five must be addressed together:

1. `allow_auto_merge` is off by default — GitHub's auto-merge can't be enabled.
2. Nothing requests auto-merge — green checks never merge a PR by themselves.
3. Branch protection requires **1 approving review**, and Dependabot never
   receives one.
4. Branch protection is **strict** (the branch must be up to date) and
   **dismisses stale reviews**. Every merge leaves the other open Dependabot PRs
   behind `main`, and auto-merge waits on a behind PR forever.
5. One PR per dependency multiplies point 4. Ten PRs need ten CI runs in a row.

Points 1–3 were diagnosed on `.github` #18–#21. Points 4–5, and the trigger
failure below, were diagnosed in December 2026, when 61 Dependabot PRs were open
across 10 repos.

## Mechanics it builds on (do not duplicate here)

- The reusable workflow:
  `.github/workflows/reusable-dependabot-automerge.yml` (this repo) — the single
  implementation; see the [workflow catalog](../../.github/skills/attested-delivery/references/workflow-catalog.md).
- The per-repo thin caller: `.github/workflows/dependabot-automerge.yml`.
- The per-repo grouping in `.github/dependabot.yml` (see *Grouping* below).
- The settings apply script:
  `docs/onboarding/org/dependabot-automerge-settings.sh` (enables
  `allow_auto_merge`, then delegates to `branch-protection.sh`).
- Branch protection itself: [branch-protection-runbook.md](branch-protection-runbook.md).
- The org automerge App identity (`vars.AUTOMERGE_CLIENT_APP_ID`) — see `RUNBOOK.md`.

## How it works

| Element | Choice | Why |
| --- | --- | --- |
| Scope | **patch + minor + re-pins without a semver type** | Low risk and gated by the required checks; major keeps a human in the loop. Every dependency in a grouped PR must be allowed, or the whole PR waits. |
| Gate | `dependabot/fetch-metadata` | Reads each updated dependency's semver `update-type`. A SHA re-pin or digest bump has none. |
| Approver | **org automerge App** | Dependabot can't approve its own PR; the App's review satisfies the required 1 review. A merge made with the App token also triggers the `push` workflows on `main`, which a `GITHUB_TOKEN` merge does not. |
| Trigger | `pull_request` + `push` to `main` | See *The trigger* below. |
| Merge | `gh pr merge --auto --squash` | Waits for required checks + up-to-date branch, then merges. |
| Refresh | job `refresh`, on `push` to `main` | Updates **one** armed, green, behind Dependabot PR and re-approves it. The merge it leads to triggers the job again, so a queue drains one PR at a time. |

### The trigger — never `pull_request_target`

GitHub blocks the `pull_request_target` event on public repositories by default.
A workflow that uses it ends in `startup_failure` before any job starts, with
this annotation on the run page:

> GitHub restricts `pull_request_target` on public repositories by default. To
> allow the event trigger, configure an Actions policy.

This silently stopped auto-merge in every org repo from about 7 December 2026.
The org does not re-allow the event. Callers use `pull_request` instead.

### The App key lives in two secrets stores

A run that Dependabot triggers reads **only Dependabot secrets**. Actions secrets
are not available to it. The `refresh` job runs on `push`, as whoever merged, and
reads **Actions secrets**. So the App private key must exist under the same name
in both stores:

| Store | Name | Read by |
| --- | --- | --- |
| Organization **Dependabot** secrets | `AUTOMERGE_CLIENT_APP_PRIVATE_KEY` | job `automerge` |
| Organization **Actions** secrets | `AUTOMERGE_CLIENT_APP_PRIVATE_KEY` | job `refresh` |

Both are visible to all repositories. If the Dependabot one is missing, the
`automerge` job fails with an error that names it. If the Actions one is missing,
the `refresh` job warns and does nothing.

**Security.** Neither job checks out or executes repository or PR code; both only
read metadata and call `gh`. The `automerge` job runs only when the PR author
**and** the pusher are `dependabot[bot]`, so a commit that anyone else pushes onto
a Dependabot branch is never approved. The `refresh` job only touches a PR whose
every commit was written by Dependabot or by the App's own earlier update. Do not
add a `checkout` to this workflow. Under `pull_request` the workflow file is read
from the PR, so a Dependabot PR that bumps an action used here runs the new
version; that is why major bumps and third-party owners stay behind the required
checks and `pin-check`.

**Actions bumps stay pinned.** Dependabot's `github-actions` updates remain
SHA-pinned and are still gated by `pin-check`; auto-merge does not relax that.

### Limit of the refresh job

GitHub refuses a branch update made by an App when the base branch changed a file
under `.github/workflows` and the App has no `workflows` permission. The
automerge App has `contents: write` and `pull_requests: write` only. In that case
the job prints a warning and leaves the PR; comment `@dependabot rebase` on it.
Grouping keeps this rare, because a repo seldom has more than one Dependabot PR
open per ecosystem.

## Grouping

Every repo's `.github/dependabot.yml` groups each ecosystem so that one PR
arrives per week instead of one per dependency:

```yaml
    groups:
      org-pins:                      # github-actions only
        patterns: ["modeled-information-format/*"]
      actions:                       # or npm / cargo / pip
        patterns: ["*"]
        exclude-patterns: ["modeled-information-format/*"]
        update-types: ["minor", "patch"]
```

Majors are left out of the groups on purpose: each arrives as its own PR and
waits for a person, without holding the grouped PR back.

## Roll out to a repo

```bash
# 1. Add the thin caller (worktree + PR), pinned to the reusable's SHA on .github main:
#    .github/workflows/dependabot-automerge.yml
#      on:
#        pull_request: { types: [opened, synchronize, reopened] }
#        push: { branches: [main] }
#      permissions: { contents: read, pull-requests: read, checks: read, statuses: read }
#      jobs.automerge:
#        if: github.event_name == 'push' || github.event.pull_request.user.login == 'dependabot[bot]'
#        uses: modeled-information-format/.github/.github/workflows/reusable-dependabot-automerge.yml@<sha>
#        secrets: { app-private-key: ${{ secrets.AUTOMERGE_CLIENT_APP_PRIVATE_KEY }} }

# 2. Group the repo's .github/dependabot.yml as shown under "Grouping".

# 3. Apply the settings (allow_auto_merge + branch protection, with the repo's contexts):
GH_TOKEN=<admin-token> \
  bash docs/onboarding/org/dependabot-automerge-settings.sh <owner/repo> main "<ctx>" "<ctx>" ...
```

Discover a repo's required-check contexts exactly as in the
[branch-protection runbook](branch-protection-runbook.md#discover-a-repos-contexts).

## Verify

```bash
# allow_auto_merge is on:
gh api "/repos/<owner/repo>" --jq '.allow_auto_merge'

# The workflow starts at all (startup_failure means a blocked trigger):
gh run list --repo <owner/repo> --workflow dependabot-automerge.yml --limit 5

# Then on a live Dependabot PR, expect: the App posts an APPROVED review and
# auto-merge is enabled; on existing PRs trigger a re-run with "@dependabot rebase".
gh pr view <num> --repo <owner/repo> --json reviewDecision,autoMergeRequest \
  --jq '{review: .reviewDecision, autoMerge: (.autoMergeRequest != null)}'
```

An allowed PR auto-approves + auto-merges once required checks are green; a
**major** PR stays open awaiting manual merge (expected).

## Scope & exclusions

- **In scope:** every active org repo with CI. Roll out is tracked under epic
  `.github#23`, one sub-issue per repo.
- **Deferred N/A:** empty repos (no commits/branch) and private template repos —
  no Dependabot/CI to gate yet; revisit when they have content.

## Prerequisites

The org automerge App must have `pull_requests: write`
and `contents: write` and be installed org-wide (it is — verify with
`GET /orgs/modeled-information-format/installation` via an App JWT if in doubt;
its `repository_selection` is `all` for an org-wide install). Its approval is what
satisfies branch
protection's required review; do not lower `required_approving_review_count` to 0
to work around a missing App.
