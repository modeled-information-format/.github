# Six-App Fleet — Reference

The org's automation authenticates as **six least-privilege GitHub Apps**. Each
mints short-lived installation tokens via SHA-pinned
`actions/create-github-app-token` using its OAuth **client-id** (the deprecated
numeric `app-id` is retired as an auth input). Governed by
[ADR-011](../../adr/ADR-011-least-privilege-app-fleet.md); the machine-readable
source of truth is [`auth/apps.json`](../../../auth/apps.json).

## The fleet

Every app's client-id lives in an org **variable** and its private key in an org
**secret**, both at visibility **All**.

| Role | App name | Client ID | App ID | Variable (client-id) | Secret (private key) |
| --- | --- | --- | --- | --- | --- |
| `ci` | MIF CI | `Iv23liwIhF5oJTKzV2LP` | `4186958` | `CI_CLIENT_APP_ID` | `CI_CLIENT_APP_PRIVATE_KEY` |
| `catalog` | MIF Catalog | `Iv23liSw92oSTGWAOCGO` | `4187002` | `CATALOG_CLIENT_APP_ID` | `CATALOG_CLIENT_APP_PRIVATE_KEY` |
| `pages` | MIF Pages | `Iv23liT9K2pQNdziydw4` | `4187014` | `PAGES_CLIENT_APP_ID` | `PAGES_CLIENT_APP_PRIVATE_KEY` |
| `automerge` | MIF Automerge | `Iv23li1wVKsTbJ0tVv2d` | `4187029` | `AUTOMERGE_CLIENT_APP_ID` | `AUTOMERGE_CLIENT_APP_PRIVATE_KEY` |
| `release` | MIF Release | `Iv23lii4nELn3fIt6FsT` | n/a | `RELEASE_CLIENT_APP_ID` | `RELEASE_CLIENT_APP_PRIVATE_KEY` |
| `issues` | MIF Issues | — (not yet created) | — (not yet created) | `ISSUES_CLIENT_APP_ID` | `ISSUES_CLIENT_APP_PRIVATE_KEY` |

## Common configuration

Identical across all six apps, **except** `issues`' Organization permissions
(see [its section](#issues--issuessub-issuesmilestonesdiscussionsprojects-v2-write)
below — it is the first app in the fleet that needs one):

| Setting | Value |
| --- | --- |
| Homepage URL | `https://mif-spec.dev` |
| Callback URL | blank |
| Setup URL | blank |
| Webhook | inactive — a token-minting identity, not webhook-driven |
| Organization permissions | none (all No access), except `issues` — see below |
| Account permissions | none (all No access) |
| Event subscriptions | none |
| Installation | only `modeled-information-format`, all repositories |
| `Metadata` | Read-only (set automatically by GitHub) |

Every repository permission not listed for an app below is **No access**.

## Repository permissions

### `ci` — CI / OpenSSF Scorecard identity

Read-only cross-repo CI, primarily OpenSSF Scorecard reading branch protection.
`Administration: Read-only` is what lets Scorecard score Branch-Protection from the
real settings.

| Permission | Level |
| --- | --- |
| Administration | Read-only |
| Checks | Read-only |
| Contents | Read-only |
| Issues | Read-only |
| Pull requests | Read-only |
| Actions | Read-only |

### `catalog` — marketplace catalog updates

Re-pins external plugin entries in the Claude Code plugin marketplace catalog to
their latest attested release and opens auto-merge PRs. It also opens the PR that
re-vendors the mif-docs skills in `mif-rs` at the latest attested
`mif-docs-plugin` release (`mif-rs/.github/workflows/vendor-skills.yml`), which
mints a token narrowed to contents and pull requests.

| Permission | Level |
| --- | --- |
| Contents | Read and write |
| Pull requests | Read and write |
| Actions | Read and write |

### `pages` — cross-repo org Pages deploy

Cross-repo GitHub Pages deploy/notify: docs-source repos build, then notify the
`github.io` assembly repo to compose and deploy.

| Permission | Level |
| --- | --- |
| Contents | Read and write |
| Pages | Read and write |
| Actions | Read and write |

### `automerge` — Dependabot auto-merge

Approves and enables auto-merge on Dependabot PRs (Dependabot cannot approve its
own PR).

| Permission | Level |
| --- | --- |
| Contents | Read and write |
| Pull requests | Read and write |

### `release` — release publish / contents

Authenticates the `gh release` / contents-write steps in release workflows. Keyless
OIDC attestation is unchanged and does not use this app.

| Permission | Level |
| --- | --- |
| Contents | Read and write |
| Packages | Read and write (only where the repo publishes packages) |

### `issues` — Issues/sub-issues/Milestones/Discussions/Projects-v2 write

Write identity for planning-plugin CI (currently `gdlc`'s live integration tests):
creates/updates issues and sub-issues, Milestones, Discussions, and org-level
Projects v2 items and field values against a sandbox repo. `GITHUB_TOKEN` is
rejected for org-level Projects v2 mutations, so this is the first app in the
fleet that needs an **Organization** permission, not just Repository ones.

| Permission | Level |
| --- | --- |
| Issues | Read and write |
| Pull requests | Read and write |
| Discussions | Read and write |

| Organization permission | Level |
| --- | --- |
| Projects | Read and write |

## Icon colors

One accent per role on the MIF dark field (`ci` and `automerge` reuse the brand
accents); distinct in hue and lightness so a one-letter glyph reads on a dark
avatar and the set stays colorblind-distinguishable.

| App | Hex | Rationale |
| --- | --- | --- |
| `ci` | `#34D3E8` | machine-cyan, a read-only machine identity |
| `catalog` | `#A371F7` | violet, marketplace / catalog |
| `pages` | `#3FB950` | green, deploy / live site |
| `automerge` | `#F5B642` | human-amber, the approval Dependabot cannot give |
| `release` | `#F2557D` | rose-red, ship / cut a release |
| `issues` | `#1F6FEB` | GitHub blue, the planning/issue-tracking write path |

## Credential provisioning

`gh secret/variable set --org` is not used here — the org-admin token is a
fine-grained PAT the CLI's org path does not accept — so credentials are set via
the REST API with that token. The **variable** holds the client-id
(`Iv23...`, not the numeric app id); the **secret** holds the private key,
libsodium-sealed against the org public key.

```bash
TOK=<org-admin token>

# Variable (client-id), visibility all — idempotent (update if it exists, else create):
NAME=CI_CLIENT_APP_ID VALUE=Iv23xxxxxxxxxxxx
curl -fsS -X PATCH -H "Authorization: Bearer $TOK" -H "X-GitHub-Api-Version: 2022-11-28" \
  "https://api.github.com/orgs/modeled-information-format/actions/variables/$NAME" \
  -d "{\"value\":\"$VALUE\",\"visibility\":\"all\"}" \
  || curl -fsS -X POST -H "Authorization: Bearer $TOK" -H "X-GitHub-Api-Version: 2022-11-28" \
    https://api.github.com/orgs/modeled-information-format/actions/variables \
    -d "{\"name\":\"$NAME\",\"value\":\"$VALUE\",\"visibility\":\"all\"}"

# Secret (private key): GET the org public key, sealed-box encrypt the PEM against
# it, then PUT { encrypted_value, key_id, visibility: "all" } to
# /orgs/modeled-information-format/actions/secrets/CI_CLIENT_APP_PRIVATE_KEY
```

The same pair is set for every `<ROLE>_CLIENT_APP_ID` / `<ROLE>_CLIENT_APP_PRIVATE_KEY`.

## Related

- [ADR-011](../../adr/ADR-011-least-privilege-app-fleet.md) — the decision record.
- [`auth/apps.json`](../../../auth/apps.json) — the machine-readable source of truth.
- `.github/workflows/app-manifest-validate.yml` — the gate that keeps `auth/apps.json`
  consistent (SHA pin, role/name match, uniqueness, permission enums, consumer paths).
