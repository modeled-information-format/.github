# Dependabot Auto-Merge Runbook — Hands-Off Dependency Updates

This runbook defines how every `modeled-information-format` repo **merges
Dependabot updates without a person** once their required checks are green, and
how to roll the mechanism out to a repo. A patch or minor bump, a SHA re-pin of
one of this org's own actions or reusable workflows, or a container image digest
bump that passes CI merges itself. Major bumps stay manual, and so does a SHA
re-pin of a third-party action (an action pinned to an untagged commit follows
branch commits, which nobody released).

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
| Scope | **patch + minor + org SHA re-pins + image digest bumps** | Low risk and gated by the required checks; major keeps a human in the loop. Every dependency in a grouped PR must be allowed, or the whole PR waits. |
| Gate | `dependabot/fetch-metadata` | Reads each updated dependency. A re-pin is recognised by the shape of its new version (a 40-character SHA, or a sha256 digest in the docker ecosystem), not by a missing `update-type`: the action invents a type when it can parse the old version, and two SHAs that start with a digit compare as "major". |
| Approver | **org automerge App** | Dependabot can't approve its own PR; the App's review satisfies the required 1 review. A merge made with the App token also triggers the `push` workflows on `main`, which a `GITHUB_TOKEN` merge does not. |
| Trigger | `pull_request`; `push` to `main`, hourly `schedule`, `workflow_dispatch` | See *The trigger* below. The timer exists because a push run cannot see a PR whose checks are still running. |
| Approval | reviews API with `commit_id` | The approval and the merge request both name the commit the run examined. If the branch moved while the run was queued, nothing unexamined is approved. |
| Merge | `gh pr merge --auto --squash --match-head-commit` | Waits for required checks + up-to-date branch, then merges. |
| Disarm | `gh pr merge --disable-auto` | A PR that is no longer allowed (Dependabot added a major to a group) is disarmed, so it cannot merge on an old decision. |
| Refresh | job `refresh` | Updates **one** approved, armed, behind Dependabot PR (least recently updated first) and re-approves it. The merge it leads to triggers the job again, so a queue drains one PR at a time. It also repairs a PR that an earlier run updated but failed to re-approve. |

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
are not available to it. The `refresh` job runs on `push`, on a timer and on
demand, and reads **Actions secrets**. So the App private key must exist under the same name
in both stores:

| Store | Name | Read by |
| --- | --- | --- |
| Organization **Dependabot** secrets | `AUTOMERGE_CLIENT_APP_PRIVATE_KEY` | job `automerge` |
| Organization **Actions** secrets | `AUTOMERGE_CLIENT_APP_PRIVATE_KEY` | job `refresh` |

Both are visible to all repositories. If the Dependabot one is missing, the
`automerge` job fails with an error that names it. If the Actions one is missing,
the `refresh` job warns and does nothing.

**Security.** Neither job checks out or executes repository or PR code; both only
read metadata and call `gh`. Do not add a `checkout` to this workflow.

- The `automerge` job runs only when the PR author **and** the pusher are
  `dependabot[bot]`. It approves the exact commit that triggered it, reads the
  PR head before and after, and withdraws the approval if the branch moved.
- The `refresh` job picks only a PR that is **approved on its current head** and
  armed. That approval is the evidence that the gate, or a person, accepted
  exactly that commit: branch protection dismisses a review on any later push.
  Git author names are not consulted, because anyone who can push can set them.
- After updating a branch, `refresh` approves the new head only if it is the
  merge GitHub itself made: two parents, the first being the approved commit,
  the second already on the base branch, with a signature GitHub verified and
  `web-flow` as committer.
- `refresh` selects with the run's read-only token. The App key is loaded only
  when there is a PR to work on.
- Each token is narrowed with `permission-*` inputs. Only the `refresh` token
  may write workflow files; the `automerge` token and the catalog hub's approval
  token may not.
- This design depends on `dismiss_stale_reviews` being on (the org standard in
  `branch-protection.sh`). Do not roll the workflow out to a repo without it.

**Accepted risks.** These come from the design and are not fixed by it:

- *The key meets unreviewed action code in `.github`.* Under `pull_request` the
  workflow file is read from the PR. In this repo the caller uses the local
  reusable, so a Dependabot PR that bumped `dependabot/fetch-metadata` or
  `actions/create-github-app-token` would run the new version with the App key
  as soon as it opened. `.github/dependabot.yml` therefore **ignores those two
  actions**; bump them by hand in a PR a person opens (the job does not run on
  a person's PR). Other repos pin the reusable by SHA, and an `org-pins` PR only
  moves that pin to code already on `.github` `main`.
- *Image digest bumps merge without a person* (`digests`, default `true`, owner
  decision 2026-12-22). A re-pointed or compromised tag ships once the required
  checks pass. Set `digests: false` in a caller to hold them.
- *Dependabot stops maintaining a refreshed PR.* Once the App's merge commit is
  on the branch, Dependabot no longer rebases it. If it later conflicts, comment
  `@dependabot recreate`.
- *CI on a refreshed PR runs with Actions secrets.* The first run, triggered by
  Dependabot, gets a read-only token and Dependabot secrets only. The run after
  the App's update runs as the App, with every Actions secret those jobs
  reference. Keep secrets out of PR-triggered jobs that install or run
  dependency code.

**Actions bumps stay pinned.** Dependabot's `github-actions` updates remain
SHA-pinned and are still gated by `pin-check`; auto-merge does not relax that.

### Why the App has `workflows: write`

GitHub refuses a branch update made by an App when the base branch changed a file
under `.github/workflows` and the App has no `workflows` permission. Every
`github-actions` Dependabot merge changes such a file, so without the permission
the refresh job would fail in its most common case. The automerge App therefore
has `contents: write`, `pull_requests: write` and `workflows: write`
(`auth/apps.json`). If an update is still refused, the job warns, skips that PR
and tries the next one; comment `@dependabot rebase` on the skipped PR.

## Grouping

Every repo's `.github/dependabot.yml` groups each ecosystem so that one PR
arrives per week instead of one per dependency:

```yaml
    groups:
      codeql-action:                 # github-actions only; every update type,
        patterns: ["github/codeql-action/*"]   # so init/analyze/upload-sarif move together
      org-pins:                      # github-actions only
        patterns: ["modeled-information-format/*"]
      actions:                       # or npm / cargo / pip
        patterns: ["*"]
        exclude-patterns: ["modeled-information-format/*"]
        update-types: ["minor", "patch"]
```

Majors are left out of the groups on purpose: each arrives as its own PR and
waits for a person, without holding the grouped PR back. The exception is a set
of actions that must share one version, such as `github/codeql-action/*`: give it
its own group with no `update-types` filter, placed first (the first matching
group wins).

## Roll out to a repo

```bash
# 1. Add the thin caller (worktree + PR), pinned to the reusable's SHA on .github main:
#    .github/workflows/dependabot-automerge.yml
#      on:
#        pull_request: { types: [opened, synchronize, reopened] }
#        push: { branches: [main] }
#        schedule: [{ cron: '<minute> * * * *' }]
#        workflow_dispatch:
#      permissions: { contents: read, pull-requests: read }
#      jobs.automerge:
#        if: github.event_name != 'pull_request' || github.event.pull_request.user.login == 'dependabot[bot]'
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

The org automerge App must have `pull_requests: write`,
`contents: write` and `workflows: write`, and be installed org-wide (it is — verify with
`GET /orgs/modeled-information-format/installation` via an App JWT if in doubt;
its `repository_selection` is `all` for an org-wide install). Its approval is what
satisfies branch
protection's required review; do not lower `required_approving_review_count` to 0
to work around a missing App.
