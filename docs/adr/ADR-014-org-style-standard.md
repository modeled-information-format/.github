---
title: "Org Style Standard Inherited from MIF"
description: "One style for every org repo and site, from existing practice: a canonical stylesheet copied to each site with a lock file and a sync workflow, records at docs/adr/ADR-NNN-kebab-title.md, a plural tutorials folder, Astro 7.5.3 and Starlight 0.43.4 pinned exactly, and MIF practice over the plugin."
type: adr
category: process
tags:
  - style
  - brand
  - documentation
  - governance
  - sites
status: accepted
created: 2026-12-23
updated: 2026-12-23
author: MIF Maintainers
project: modeled-information-format
technologies:
  - astro
  - starlight
  - css
  - github-actions
audience:
  - developers
  - architects
  - maintainers
related:
  - ADR-002-reusable-quality-gate-architecture.md
  - ADR-009-branch-protection-standardization.md
  - ADR-011-least-privilege-app-fleet.md
---

# ADR-014: Org Style Standard Inherited from MIF

## Status

Accepted

## Context

### Background and Problem Statement

Every repository in the `modeled-information-format` org is required to follow
the style of the `MIF` repository, in its files and on its website. An audit
of the default branch of all 20 org repositories on 2026-12-23 found that they
do not. The audit is in the
[style alignment PRD](../plans/style-alignment/prd.md).

The gaps that need a decision are these:

- The brand stylesheet `mif-brand.css` exists in several versions across the
  sites. Each site holds its own hand-edited copy. Only the `mif-retrieval`
  copy carries the light-theme accents the brand tokens define.
- Decision records sit in four places with three file namings: `adr/` at the
  root of `MIF` (`ADR-NNN-`), `docs/adr` (`NNNN-` and `adr-NNN-`),
  `docs/adrs` (`adr-NNN-`) and `docs/decisions` (`NNNN-`).
- The tutorial folder is `tutorials` in some repositories and `tutorial` in
  others.
- Sites run different Astro and Starlight versions, some pinned exactly and
  some as ranges.
- The `project-standards` plugin in `claude-code-plugins` states rules that
  differ from what `MIF` does.

The org needs one answer to each, so that a written style guide and one
shared check can exist.

### Current Limitations Before This Decision

- A brand change is a hand edit in every site repository. Nothing says which
  version a site holds, and nothing detects a copy that has drifted.
- No single path finds a repository's decision records. Tools and readers
  must know each repository's own folder and numbering.
- The `structured-madr` action defaults to `docs/decisions`. The
  `project-standards` audit requires that folder. `MIF` uses neither.
- A site can pick up a new framework release on any install where the
  version is a range, so two builds of one commit can differ.
- A contributor has two written sources, the plugin and practice, and they
  disagree.

## Decision Drivers

### Primary Decision Drivers

1. **Inherited, not invented**: each rule SHALL be an existing practice of
   `MIF` or an existing site. Where repositories disagree, one existing
   practice is picked. A new mechanism is added only where practice has a gap.
2. **One place to change the brand**: a brand change SHALL be made in one
   file, and every site SHALL be able to show which version of that file it
   holds.
3. **Mechanically checkable**: a rule SHALL be one a workflow can check from
   the files in a repository, without network access to a registry or a
   judgment call, wherever that is possible.

### Secondary Decision Drivers

1. **No new published artifact**: the org has one maintainer. A choice that
   adds a package to release, version and secure costs more than it returns.
2. **Fewest renames**: among existing practices, prefer the one that moves
   the fewest files, unless that conflicts with driver 1.
3. **Reproducible site builds**: the same commit SHALL build the same site.

## Considered Options

Options 1 to 3 answer how the stylesheet reaches each site. Options 4 to 6
answer where decision records live. The three smaller choices (the folder
name, the pinned versions, and which written source wins) each had one
alternative, stated in the Decision section.

### Option 1: Canonical stylesheet, copied to each site, with a lock file and a sync workflow (chosen)

**Description**: `brand/mif-brand.css` in `.github` is the canonical file.
Each site holds a byte-identical copy and a `mif-brand.css.lock` beside it
that records the source commit and the SHA-256 digest. A workflow in `.github`
opens a pull request in each unarchived site repository when the canonical
file changes. The `style-gate` check fails a copy that differs from the
canonical file at its recorded commit.

**Advantages**:

- Keeps what every site already does: a local file loaded through Starlight
  `customCss`. No site build changes.
- A site builds with no access to a registry or to another repository.
- The lock file states exactly which version a site holds, and a check can
  prove it.
- Nothing new is published.

**Disadvantages**:

- A copy lags the canonical file until its sync pull request is merged and
  the site is redeployed.
- One brand change opens one pull request per site repository.
- The sync workflow writes to other repositories, so it needs an App token
  with that reach.
- An archived repository gets no pull request. Its copy stays behind until it
  is next unarchived.

**Risk Assessment**:

- **Technical Risk**: Low. A file copy, a digest and a pull request.
- **Schedule Risk**: Low. One workflow and one check.
- **Ecosystem Risk**: Low. Follows the org's existing pattern of a central
  workflow that opens pull requests in other repositories.

### Option 2: Publish the stylesheet as an npm package (rejected)

**Description**: Release the stylesheet and tokens as a versioned npm
package. Each site depends on it and loads the stylesheet from
`node_modules`.

**Advantages**:

- The standard way to share a stylesheet between sites.
- Dependabot already opens version pull requests.
- No copy sits in a site repository.

**Disadvantages**:

- A new published artifact to release, sign, attest and secure, under the
  org's attested-delivery rules.
- A site build gains a registry dependency for its own brand.
- The owner ruled it out: the PRD lists publishing the brand as an npm
  package as a non-goal.

**Risk Assessment**:

- **Technical Risk**: Medium. A release pipeline for one CSS file.
- **Schedule Risk**: Medium. The package must ship before any site can move.
- **Ecosystem Risk**: Medium. A registry account and a name to maintain.

### Option 3: Unchecked copies (status quo, rejected)

**Description**: Each site keeps its own `mif-brand.css` and edits it by
hand.

**Advantages**:

- Nothing to build.
- A site can adjust its own copy at once.

**Disadvantages**:

- This is how the copies drifted apart.
- No site can say which version it holds.
- A brand change is a hand edit in every repository.

**Risk Assessment**:

- **Technical Risk**: Low to build, since nothing is built.
- **Schedule Risk**: None.
- **Ecosystem Risk**: High. The sites keep reading as different products.

### Option 4: `docs/adr/ADR-NNN-kebab-title.md` (chosen)

**Description**: Decision records live in `docs/adr/`, named
`ADR-NNN-kebab-title.md`, three digits, in sequence from 001. This is the
file naming `MIF` uses, in the folder most repositories use.

**Advantages**:

- `docs/adr` is already the folder in `.github`, `doc-site`, `mif-rs`,
  `mif-docs-plugin` and `obsidian-plugin`.
- The `ADR-NNN` name matches the `ADR-NNN:` title the Structured MADR
  validator requires, and it is how `MIF` and `.github` records are cited.
- Records sit under `docs/` with the rest of the documentation.

**Disadvantages**:

- 27 `MIF` record paths change, from `adr/` to `docs/adr/`.
- Records in `mif-rs`, `mif-docs-plugin`, `obsidian-plugin`, `ontologies`,
  `mif-release`, `structured-madr`, `doc-site` and `mnemonic` are renamed,
  moved or both.
- Every rename breaks inbound links from outside the repository.
- The `structured-madr` action's default path is `docs/decisions`, so every
  caller must set `path: docs/adr`.

**Risk Assessment**:

- **Technical Risk**: Low. Renames, with links fixed in the same pull
  request.
- **Schedule Risk**: Medium. Most repositories with records are touched.
- **Ecosystem Risk**: Medium. External links to old paths stop resolving.

### Option 5: Root `adr/` (rejected)

**Description**: Follow `MIF` in full: records in `adr/` at the repository
root.

**Advantages**:

- No `MIF` path changes.
- Exactly what the reference repository does today.

**Disadvantages**:

- Only `MIF` uses it. Every other repository with records would move them
  out of `docs/`.
- Records would sit outside the docs folder that sites publish from.

**Risk Assessment**:

- **Technical Risk**: Low.
- **Schedule Risk**: Medium. More repositories move than under Option 4.
- **Ecosystem Risk**: Medium. The same link breakage, in more places.

### Option 6: `docs/decisions/NNNN-kebab-title.md` (rejected)

**Description**: The location and naming the `project-standards` plugin
states and the `structured-madr` action defaults to.

**Advantages**:

- Matches the plugin and its audit as written. No plugin change.
- Matches the action's default path.
- Already used by `ontologies`, `mif-release` and `structured-madr`.

**Disadvantages**:

- Not what `MIF` does, in folder or in file name. It fails driver 1.
- The 27 `MIF` records and the 13 `.github` records would be both moved and
  renumbered to four digits, changing how each one is cited.

**Risk Assessment**:

- **Technical Risk**: Low.
- **Schedule Risk**: Medium.
- **Ecosystem Risk**: High. Record numbers cited in specifications, issues
  and other records would change form.

## Decision

The org adopts one style standard, stated in
[`STYLE-GUIDE.md`](../../STYLE-GUIDE.md). This record fixes the five choices
that needed a decision. The owner made each one on 2026-12-23.

**(a) The stylesheet is copied, locked and synced (Option 1).**
`brand/mif-brand.css` in `.github` is the canonical file. Each site holds a
byte-identical copy at `src/styles/mif-brand.css` or
`site/src/styles/mif-brand.css`, loaded through Starlight `customCss`. A lock
file `mif-brand.css.lock` sits beside the copy:

```json
{
  "source": "modeled-information-format/.github",
  "path": "brand/mif-brand.css",
  "commit": "<40-char sha>",
  "sha256": "<hex digest of the file>"
}
```

A sync workflow in `.github` opens a pull request in each unarchived site
repository when the canonical file changes. No other site source file holds a
hard-coded hex color.

**(b) Decision records live at `docs/adr/ADR-NNN-kebab-title.md` (Option
4).** Three digits, in sequence from 001, in Structured MADR format, validated
by the `structured-madr` action. A record that moves keeps its number.

**(c) The tutorial folder is `tutorials`, plural.** The four Diataxis folders
are exactly `tutorials`, `how-to`, `reference` and `explanation`. The
alternative was `tutorial`, singular, which `ontologies`, `mif-release`,
`obsidian-plugin` and the `project-standards` plugin use. `tutorials` is what
`doc-site`, `mif-retrieval`, `mif-docs-plugin` and `mnemonic` use.

**(d) Every site is built with Astro 7.5.3 and Starlight 0.43.4, pinned
exactly.** No caret, no tilde, no range. The alternative was to leave each
site on its own version or range. The org landing page, `index.html` in
`.github`, is the one exception: it stays a single hand-written page styled
from the brand tokens.

**(e) `MIF` practice wins over the `project-standards` plugin.** Where the
plugin states a rule that differs from `STYLE-GUIDE.md`, the plugin and its
audit are changed to agree. The alternative was to change `MIF` to match the
plugin.

**Decided by the owner, and derived.** The owner decided the five choices
above, the lock file's name and four fields, the exact version numbers, and
that `structured-madr` keeps its own name, domain and logo. The following
were derived from those decisions and from reading the default branches, and
were not separately decided: the list of repositories each choice touches,
the count of records that move, the wording of each rule in
`STYLE-GUIDE.md`, and the entries of the "MIF ecosystem" sidebar group, which
were copied from the existing sites' configurations.

## Consequences

### Positive

1. **One brand file**: a brand change is one edit in `.github`. Each site's
   lock file says which version it holds, and `style-gate` proves the copy
   matches.
2. **One path to decision records**: `docs/adr/` in every repository, with
   one naming.
3. **One written source**: the plugin, its audit and the style guide state
   the same rules.
4. **Reproducible site builds**: an exact pin means the same commit resolves
   the same framework versions.

### Negative

1. **27 `MIF` record paths change**: `adr/ADR-NNN-*.md` becomes
   `docs/adr/ADR-NNN-*.md`. Links to them from other repositories, from
   issues and from outside the org break unless each is found and fixed.
   Links from outside the org cannot be fixed.
2. **Records are renamed in most other repositories**: four-digit and
   lower-case names become `ADR-NNN`. A record cited as `0007` is now cited
   as `ADR-007`.
3. **Copies can lag**: between a change to the canonical stylesheet and the
   merge and redeploy of each sync pull request, sites show the earlier
   brand. Archived repositories lag until they are next unarchived.
4. **Folder renames break URLs**: moving `tutorial` to `tutorials`, and
   `guides` to `how-to` on the Structured MADR site, changes published page
   addresses. Inbound links and search results break.
5. **Exact pins need upkeep**: a framework fix reaches a site only through a
   version pull request in every site repository. For a site whose default
   branch is already on a later release than the pin, the pin is a step back.
6. **The plugin's own tests and evals change**: the `project-standards`
   skills, audit script, tests and evals that state `docs/decisions`,
   `NNNN-`, `tutorial` and a README with no image or badge row are rewritten.
7. **The `structured-madr` action's default no longer fits the org**: every
   caller sets `path: docs/adr`. A caller that forgets validates nothing.

### Neutral

1. **The brand itself does not change**: colors, type, logo and voice stay
   as the `mif-brand` skill states them.
2. **Sites keep loading a local file**: the `customCss` wiring is as it was.
3. **`structured-madr` keeps its identity**: its name, its domain and its
   logo stay. It takes the stylesheet.
4. **Record numbers are kept**: a moved record keeps its number, so a
   citation by number still names the same decision.

## Decision Outcome

The org has one style, held in one repository, with one check. Each of the
five choices is an existing practice, picked by the owner where repositories
disagreed. The lock file and the sync workflow are the only new mechanisms.

Mitigations for the accepted negatives: a moved record's links inside its
repository are updated in the same pull request; the style guide says the
structured-madr caller must set `path: docs/adr`; the lock file makes a
lagging copy visible instead of silent. Three negatives are not mitigated:
links from outside the org to moved records and renamed pages, the upkeep of
exact pins, and the lag of archived repositories.

### Implementation

Work items, in order. Each is one or more tasks in the
[task list](../plans/style-alignment/tasks.md).

1. **Add the canonical files** to `.github`: the `mif-brand` skill,
   `brand/mif-brand.css`, the banned words list, the `.editorconfig` and the
   markdownlint configuration.
2. **Write `STYLE-GUIDE.md`** and link it from `docs/README.md`.
3. **Add the reusable `style-gate` workflow**, with every action pinned to a
   commit SHA, and test it against one passing and one failing fixture per
   check.
4. **Add the sync workflow** that opens the copy pull request in each
   unarchived site repository.
5. **Apply the standard to each repository**, one pull request each: replace
   the stylesheet copy and add its lock file, pin the versions, move and
   rename decision records and fix links, rename docs folders, and call
   `style-gate`.
6. **Change the `project-standards` plugin** and its audit to agree with
   `STYLE-GUIDE.md`.
7. **Make `style-gate` a required check** on every public repository. It
   runs unrequired on the unarchived private repositories.

## Related Decisions

- [ADR-002: Reusable Attested Quality-Gate Architecture](ADR-002-reusable-quality-gate-architecture.md). The `style-gate` workflow is a reusable workflow in `.github`, called by each repository through a SHA-pinned caller, as that record requires.
- [ADR-009: Branch-Protection Standardization](ADR-009-branch-protection-standardization.md). Making `style-gate` a required check adds one entry to the required checks that record standardizes.
- [ADR-011: Least-Privilege App Fleet](ADR-011-least-privilege-app-fleet.md). The sync workflow opens pull requests in other repositories and takes its token from one of the Apps that record defines.

## Links

- [Structured MADR](https://smadr.dev/). The record format and the validator this decision names.
- [Diataxis](https://diataxis.fr/). The four documentation kinds the folder names come from.
- [Starlight: CSS and styling](https://starlight.astro.build/guides/css-and-tailwind/). The `customCss` option each site loads its copy through.

## More Information

- **Date:** 2026-12-23
- **Source:** `docs/plans/style-alignment/prd.md`,
  `docs/plans/style-alignment/tasks.md`, `STYLE-GUIDE.md`,
  `brand/mif-brand.css`, `.github/skills/mif-brand/`, and the default branch
  of each org repository as read on 2026-12-23.
- **Related ADRs:** ADR-002, ADR-009, ADR-011

## Audit

### 2026-12-23

**Status:** Pending

**Findings:**

| Finding | Files | Lines | Assessment |
|---------|-------|-------|------------|
| The canonical stylesheet exists, states that copies are byte-identical, and carries light-theme overrides | `brand/mif-brand.css` | L5-L8, L48 | compliant |
| Site stylesheet copies differ: three distinct digests across the nine sites read (`MIF`, `doc-site`, `mif-rs`, `mif-retrieval`, `claude-code-plugins`, `structured-madr`, `ontologies`, `mif-docs-plugin`, `mif-release`); only `mif-retrieval` has a light-theme accent block | `<site>/src/styles/mif-brand.css` on each default branch | whole file | compliant (pre-decision state confirmed) |
| No site has a `mif-brand.css.lock` | each site repository | n/a | pending |
| `MIF` holds 27 records at the repository root | `MIF/adr/ADR-001-*.md` to `ADR-027-*.md` | n/a | pending (move to `docs/adr/`) |
| The plugin states `docs/decisions/NNNN-kebab-title.md`, four digits | `claude-code-plugins/plugins/project-standards/skills/decision-records/SKILL.md` | L12 | pending (change to agree) |
| The plugin states a singular `tutorial/` folder and a README with no hero image or badge row | `claude-code-plugins/plugins/project-standards/skills/documentation/SKILL.md` | L14, L70 | pending (change to agree) |
| `MIF` declares Astro `^7.5.2` and Starlight `^0.43.3`, as ranges | `MIF/package.json` | L14-L15 | pending (pin exactly) |
| `mif-retrieval` pins Astro `7.5.2` and Starlight `0.43.3` | `mif-retrieval/site/package.json` | L16-L17 | pending |
| `mif-docs-plugin` pins Astro `7.5.3` and Starlight `0.43.4`, the decided pair | `mif-docs-plugin/site/package.json` | L14-L15 | compliant |
| `doc-site` declares Astro `^7.5.2` and Starlight `^0.43.4` | `doc-site/package.json` | L11-L12 | pending |
| `mif-rs` pins Astro `7.4.13` and Starlight `0.41.3` | `mif-rs/site/package.json` | L14-L15 | pending |
| The reusable `style-gate` workflow exists with its six checks | `.github/workflows/` | n/a | pending |
| The sync workflow exists | `.github/workflows/` | n/a | pending |
| A workflow in this repository runs the `structured-madr` action on `docs/adr` | `.github/workflows/` | n/a | pending (none found) |

**Summary:** The pre-decision state is confirmed on the default branches: the
stylesheet copies differ, records sit in several folders, and the plugin
states rules `MIF` does not follow. The mechanism rows are pending
implementation. The decided pair, Astro 7.5.3 with Starlight 0.43.4, is the
newest in use on a default branch on 2026-12-23. One site declares it; the
others move up from 7.4.13 or 7.5.2.

**Action Required:** Implement work items 1 to 7. Re-audit to Compliant when
every default branch passes `style-gate`.
