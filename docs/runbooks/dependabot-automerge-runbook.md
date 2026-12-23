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
each push to `main`, when the repo's pull-request workflows finish, on a
schedule (a backstop), and on demand.

| Element | Choice | Why |
| --- | --- | --- |
| Scope | **patch + minor + org SHA re-pins + image digest bumps** | Low risk and gated by the required checks; major keeps a human in the loop. Every dependency in a grouped PR must be allowed, or the whole PR waits. |
| Trigger | `push` to `main`, `workflow_run`, `schedule`, `workflow_dispatch` | See *The trigger* below. |
| Evidence | Dependabot's GitHub-signed commit | See *How a PR is judged* below. |
| Approver | **org automerge App** | Dependabot can't approve its own PR; the App's review satisfies the required 1 review. A merge that follows an App approval also triggers the `push` workflows on `main`. |
| Approval | reviews API with `commit_id` | The approval names the commit that was judged. The head is read before and after; if the branch moved, the approval is withdrawn and the PR disarmed. |
| Merge | `gh pr merge --auto --squash --match-head-commit` | Waits for required checks + up-to-date branch, then merges. |
| Disarm | `gh pr merge --disable-auto` | A PR this App armed that is no longer allowed (Dependabot added a major to a group) is disarmed, so it cannot merge on an old decision. A PR a person armed is left alone. |
| Hold | "Request changes" review | The job leaves a PR alone, entirely, while a reviewer's change request stands. That is how a person holds an allowed PR. |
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

A `push`, `workflow_run`, `schedule` or `workflow_dispatch` run has neither problem: it reads the
ordinary Actions secret `AUTOMERGE_CLIENT_APP_PRIVATE_KEY`, and the job runs only
on the default branch, so it always runs the workflow as it is on `main` (a
manual run started from another branch is skipped). A scheduled event carries
no repository details, so the workflow reads the default branch from the API
and never from `github.event.repository`.

**What starts a run.** `push` to `main` (each merge starts the next PR);
`workflow_run`, when one of the repo's pull-request workflows completes, which
is what picks up a newly opened Dependabot PR; `schedule`, a backstop only,
because GitHub delivers schedules hours late in this org; and
`workflow_dispatch`. A `workflow_run` run has the Actions secrets whoever
opened the PR whose CI finished. That is safe because the job reads nothing
from the triggering run; it lists the open Dependabot PRs and judges each from
its own evidence. Keep it that way: never read `github.event.workflow_run` in
this workflow; the `automerge-guard` job in `ci.yml` fails if either auto-merge
workflow does.

A new Dependabot PR is picked up when its CI finishes, not the moment it
opens. If `workflow_run` is missing or names the wrong workflows, it waits for
the schedule, which can be hours.

### How a PR is judged

The job does not need the PR event to know what a PR changes. A planning step,
which runs with the read-only token and no secret, gathers three kinds of
evidence for each open Dependabot PR:

1. **Who pushed.** Every push to the PR's branch, from the repository activity
   log, must have come from Dependabot or from this App. A GitHub-signed commit
   carrying Dependabot's name can also be made by a person (squash-merging a
   Dependabot PR into a scratch branch produces one), but putting it on a
   Dependabot branch takes a push, and the log names who pushed.
2. **The commits.** The first commit must be authored by `dependabot[bot]`,
   committed by GitHub's `web-flow`, and carry a signature GitHub verified. Every
   later commit must be a branch update: GitHub's signed merge of `main` into the
   commit before it, whose second parent is already on `main`, made by this App.
   A person who resolves a conflict in the web editor also produces a
   GitHub-signed merge, with content nobody reviewed; such a PR is left for a
   person.
3. **What it updates.** The first commit's message ends with Dependabot's
   machine-readable list of updated dependencies. Each entry is checked:
   - new version is a 40-character SHA: a re-pin, allowed for this org's own
     dependencies (`unversioned`);
   - new version is a sha256 digest in the docker ecosystem: allowed (`digests`);
   - an image pinned by tag and digest, listed with its tag and no update type:
     a digest bump (`digests`) when every message line that names it goes from
     one backticked 7-character digest to another and they all agree; a change
     of tag is held, a date tag included;
   - otherwise the `update-type` must be in `update-types`. When Dependabot omits
     the type (requirement updates, indirect security updates), it is worked out
     from the "from A to B" line for that dependency in the same signed message.

   Separately, every "from A to B" line in the message must itself be an allowed
   change. The list and the text can disagree, because Dependabot does not
   rewrite the list when it updates a grouped PR in place; the larger change
   decides. Versions of one to three numeric parts are compared. A line the job
   cannot classify (a pre-release, a date version) holds the PR for a person.

   **0.x versions.** The leftmost non-zero part of the old version is the
   breaking tier, as Cargo and npm treat it: `0.43` to `0.44` counts as major
   and waits for a person, although Dependabot labels it minor. `0.43.0` to
   `0.43.1` is a patch and merges.

Anything the planner cannot read counts as "not allowed", and the PR waits for a
person.

An approval counts only if it names the PR's current head commit. Where one
approval does not satisfy the review rule (two required, or a code owner), the
job approves once per head commit and then waits for the people.

**Required checks.** The planner reads the state of each PR's *required* checks
(optional checks are not consulted):

- While an approved, armed, up-to-date PR has required checks running, no branch
  is updated in that run. That PR is about to merge and would put the others
  behind again, so an update now would spend a CI run for nothing.
- A PR that is behind `main` and whose required checks have failed is not
  updated; the run prints a warning naming the failed check. If a job never
  got a runner, the job reruns it (see *The App can rerun workflow jobs*); a
  failed check needs a person.
- An approved, armed PR whose required checks failed gets the same warning.

**Security.** The job never checks out or executes repository or PR code. Do not
add a `checkout` to this workflow.

- The App key is loaded only when the planning step found work. Two tokens are
  minted, each narrowed with `permission-*` inputs: one to approve and arm, and
  a second, the only one that may write workflow files, only when a branch
  update is about to happen. The catalog hub's approval token, minted from the
  same App, cannot write contents or workflow files.
- An approval is bound to one commit, including the re-approval after a branch
  update. The head is read before and after; unless the second read confirms
  the branch still ends at that commit, the approval is withdrawn and the PR
  disarmed.
- A PR's content can never change the workflow that judges it: the job runs only
  on the default branch.
- **The repo must require at least one status check.** A PR with no required
  check reported on its head commit is not approved: with nothing required,
  GitHub would merge it the moment it is approved, whatever CI says.
- **The repo must require a review and dismiss stale reviews** (the org standard
  in `branch-protection.sh`). With no required review the job does nothing: an
  approval would mean nothing, and nothing would stop a later push from merging
  unjudged. Without stale-review dismissal, a push between two runs could merge
  on an old approval; the job cannot read branch protection to check this, so do
  not roll the workflow out to a repo without it.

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
- *The App can rerun workflow jobs* (`actions: write`, owner decision
  2026-12-23). A job that GitHub cancels (no macOS runner was free, a runner
  was preempted) reaches no verdict and GitHub never retries it, so an approved
  PR waited until someone clicked rerun. The job looks at the runs of the PR's
  own branch on its head commit, the newest of each workflow and event, and
  leaves a workflow alone while a run of it is still going. A job counts as
  lost only when it is cancelled, has no runner and no steps, and carries
  GitHub's annotation "The job was not acquired by Runner". A job that a person
  or a concurrency group cancelled has no such annotation, and one that started
  and was then cancelled (a timeout, fail-fast) has a runner; neither is rerun.
  A run in which a job failed or timed out before the first loss is left alone:
  that failure is real. With one lost job, that job alone is rerun, and GitHub
  reruns the jobs that depend on it (an "all checks pass" job), so a job that
  failed by itself is never rerun. With several lost jobs in one run GitHub
  takes one request per run, so the run's unsuccessful jobs are rerun
  together. A run is left alone after three attempts. If GitHub changes the
  annotation's wording, nothing is rerun and the PR waits for a person, as
  before. The token carries `actions: write` and nothing else, and is minted
  only when a PR's required checks failed; the PR and the annotations are read
  with the run's own read-only token. `actions: write` also allows cancelling runs and
  approving a fork's runs; this workflow calls neither.
  Set `rerun-cancelled: false` in a caller to switch it off. Until the App has
  the permission, the run prints a warning and does everything else.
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
      actions-0x:                    # this ecosystem's 0.x dependencies, minors only
        patterns: ["anchore/sbom-action"]
        update-types: ["minor"]
      actions-patch:                 # or npm-patch / cargo-patch / pip-patch
        patterns: ["*"]
        exclude-patterns: ["modeled-information-format/*"]
        update-types: ["patch"]
      actions-minor:
        patterns: ["*"]
        exclude-patterns: ["modeled-information-format/*"]
        update-types: ["minor"]
```

Patch and minor are separate groups on purpose. Dependabot labels `0.43` to
`0.44` as minor, and this workflow holds it for a person as a breaking change.
In one shared group that single bump would hold every patch in the same PR; in
its own group the patch PR still merges unattended. For the same reason the
0.x dependencies of an ecosystem get their own minor group (`*-0x`), listed
first: their minors then arrive together and wait for a person, without holding
the other minors. Add a dependency to it while its version starts with 0.

Set `open-pull-requests-limit: 10`. Held majors and 0.x minors stay open, and at
the default limit of 5 they could stop the auto-merged groups from being opened.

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
#        workflow_run: { workflows: [<this repo's PR workflows>], types: [completed] }
#        schedule: [{ cron: '<0-14>-59/15 * * * *' }]
#        workflow_dispatch:
#      permissions: { contents: read, pull-requests: read, checks: read, statuses: read }
#      jobs.automerge:
#        uses: modeled-information-format/.github/.github/workflows/reusable-dependabot-automerge.yml@<sha>
#        secrets: { app-private-key: ${{ secrets.AUTOMERGE_CLIENT_APP_PRIVATE_KEY }} }

#    workflow_run needs a reusable SHA that accepts it (after .github#123); an
#    older pin skips the job without any error. Each `workflows:` entry must
#    match a workflow's `name:` exactly, capitals included: name the workflows
#    that carry the required checks.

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

The planning step prints one line per PR that needs attention: `allowed; plan:
approve`, or `not auto-merged; these updates need a person: <name>: major`. A PR
that is already approved, armed and up to date prints nothing. A `startup_failure`
on the run list means a blocked trigger.

## Scope & exclusions

- **In scope:** every active org repo with CI. Roll out is tracked under epic
  `.github#23`, one sub-issue per repo.
- **Deferred N/A:** empty repos (no commits/branch) and private template repos —
  no Dependabot/CI to gate yet; revisit when they have content.

## Prerequisites

The org automerge App must have `pull_requests: write`,
`contents: write`, `workflows: write` and `actions: write`, and be installed org-wide (it is — verify with
`GET /orgs/modeled-information-format/installation` via an App JWT if in doubt;
its `repository_selection` is `all` for an org-wide install). Its approval is what
satisfies branch
protection's required review; do not lower `required_approving_review_count` to 0
to work around a missing App.
