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

One job, `sweep`, looks at every open Dependabot PR in the repo. It runs after
each push to `main`, every 15 minutes, and on demand.

| Element | Choice | Why |
| --- | --- | --- |
| Scope | **patch + minor + org SHA re-pins + image digest bumps** | Low risk and gated by the required checks; major keeps a human in the loop. Every dependency in a grouped PR must be allowed, or the whole PR waits. |
| Trigger | `push` to `main`, `schedule`, `workflow_dispatch` | See *The trigger* below. |
| Evidence | Dependabot's GitHub-signed commit | See *How a PR is judged* below. |
| Approver | **org automerge App** | Dependabot can't approve its own PR; the App's review satisfies the required 1 review. A merge that follows an App approval also triggers the `push` workflows on `main`. |
| Approval | reviews API with `commit_id` | The approval names the commit that was judged. The head is read before and after; if the branch moved, the approval is withdrawn and the PR disarmed. |
| Merge | `gh pr merge --auto --squash --match-head-commit` | Waits for required checks + up-to-date branch, then merges. |
| Disarm | `gh pr merge --disable-auto` | An armed, unapproved PR that is not allowed (Dependabot added a major to a group) is disarmed, so it cannot merge on an old decision. |
| Refresh | one PR per run | An allowed, approved, armed PR that is behind `main` is updated and re-approved, least recently updated first. The merge that follows starts the job again, so a queue drains one PR at a time. |

### The trigger — never a pull-request event

GitHub blocks the `pull_request_target` event on public repositories by default.
A workflow that uses it ends in `startup_failure` before any job starts, with
this annotation on the run page:

> GitHub restricts `pull_request_target` on public repositories by default. To
> allow the event trigger, configure an Actions policy.

This silently stopped auto-merge in every org repo from about 7 December 2026.
The org does not re-allow the event.

The plain `pull_request` event is not used either. A run that Dependabot triggers
reads only Dependabot secrets, so the App key would have to be stored a second
time, and such a run takes its workflow file from the PR, so a PR could change
the code that holds the key.

A `push`, `schedule` or `workflow_dispatch` run has neither problem: it reads the
ordinary Actions secret `AUTOMERGE_CLIENT_APP_PRIVATE_KEY`, and it always runs
the workflow as it is on `main`. The cost is a delay: a new Dependabot PR is
approved within 15 minutes, not at once.

### How a PR is judged

The job does not need the PR event to know what a PR changes. A planning step,
which runs with the read-only token and no secret, reads the PR's commits:

- The **first commit** must be authored by `dependabot[bot]`, committed by
  GitHub's `web-flow`, and carry a signature GitHub verified. Anyone who can push
  can write Dependabot's name on a commit; nobody but GitHub can sign it.
- **Every later commit** must be a branch update: GitHub's signed merge of `main`
  into the commit before it, whose second parent is already on `main`. The write
  step further requires that this App made it. A person who resolves a conflict
  in the web editor also produces a GitHub-signed merge, with content nobody
  reviewed; such a PR is left for a person.
- The first commit's message ends with Dependabot's machine-readable list of
  updated dependencies. Each entry is checked:
  - new version is a 40-character SHA: a re-pin, allowed for this org's own
    dependencies (`unversioned`);
  - new version is a sha256 digest in the docker ecosystem: allowed (`digests`);
  - otherwise the `update-type` must be in `update-types`. When Dependabot omits
    the type (requirement updates, indirect security updates), it is worked out
    from the "from A to B" versions in the same signed message, and only when
    both are plain `X.Y.Z`. If that fails, the PR waits for a person.

Anything the planner cannot read counts as "not allowed".

**Security.** The job never checks out or executes repository or PR code. Do not
add a `checkout` to this workflow.

- The App key is loaded only when the planning step found work, and every token
  is narrowed with `permission-*` inputs. The catalog hub's approval token, minted
  from the same App, cannot write contents or workflow files.
- An approval is bound to one commit. Branch protection dismisses a review on any
  later push, so an approval never carries over to a commit that was not judged.
  This depends on `dismiss_stale_reviews` being on (the org standard in
  `branch-protection.sh`). Do not roll the workflow out to a repo without it.
- A PR's content can never change the workflow that judges it: the workflow runs
  from `main`.

**Accepted risks.** These come from the design and are not fixed by it:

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
- *The App can write workflow files* (`workflows: write`, owner decision
  2026-12-22). GitHub refuses a branch update by an App across a change under
  `.github/workflows` without it, and every `github-actions` Dependabot merge
  makes such a change.

**Actions bumps stay pinned.** Dependabot's `github-actions` updates remain
SHA-pinned and are still gated by `pin-check`; auto-merge does not relax that.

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
#        push: { branches: [main] }
#        schedule: [{ cron: '<0-14>-59/15 * * * *' }]
#        workflow_dispatch:
#      permissions: { contents: read, pull-requests: read }
#      jobs.automerge:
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

# Run the job now and read what it decided for each PR:
gh workflow run dependabot-automerge.yml --repo <owner/repo>
gh run list --repo <owner/repo> --workflow dependabot-automerge.yml --limit 3
gh run view <run-id> --repo <owner/repo> --log | grep '#'

# On a live allowed Dependabot PR, expect an APPROVED review from the App and
# auto-merge enabled:
gh pr view <num> --repo <owner/repo> --json reviewDecision,autoMergeRequest \
  --jq '{review: .reviewDecision, autoMerge: (.autoMergeRequest != null)}'
```

The planning step prints one line per PR: `allowed; plan: approve`, or
`not auto-merged; these updates need a person: <name>: major`. A `startup_failure`
on the run list means a blocked trigger.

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
