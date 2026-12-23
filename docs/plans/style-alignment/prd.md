---
id: bcc5a92d-eaa7-41be-8921-25948c8a6ffa
type: semantic
created: '2026-12-23T22:27:23Z'
modified: '2026-12-23T22:27:23Z'
namespace: prd/org-style
title: 'PRD: Org-wide MIF style alignment'
tags:
  - prd
  - brand
  - style
  - documentation
temporal:
  '@type': TemporalMetadata
  validFrom: '2026-12-23T00:00:00Z'
  ttl: P3M
  recordedAt: '2026-12-23T22:27:23Z'
provenance:
  '@type': Provenance
  sourceType: user_explicit
  trustLevel: high_confidence
relationships:
  - type: realized-by
    target: /docs/plans/style-alignment/tasks.md
ontology:
  '@type': OntologyReference
  id: mif-docs
  version: 1.0.0
  uri: https://mif-spec.dev/ontologies/mif-docs
entity:
  name: Org-wide MIF style alignment
  entity_type: product-requirements
---

# PRD: Org-wide MIF style alignment

## Problem Statement

Every repository in the `modeled-information-format` org is required to follow
the same style as the `MIF` repository, on its website as well as in its files.
An audit of all 20 org repositories on 2026-12-23 found that they do not:

- **The brand stylesheet has drifted.** `mif-brand.css` exists in at least four
  different versions across ten sites. Only the `mif-retrieval` version carries the
  light-theme accents the brand tokens define.
- **One live site has no brand styling.** `structured-madr` (smadr.dev), the
  eleventh site, uses Starlight's default colors.
- **Two public repositories have docs and no site.** `obsidian-plugin` and
  `mnemonic` keep documentation in `docs/` that no site publishes. The org landing page in `.github` is a hand-written `index.html`.
- **Decision records sit in four places.** `adr/` at the root of `MIF`, and
  `docs/adr`, `docs/adrs` and `docs/decisions` elsewhere, with different file
  naming.
- **Six repositories have no license file.** `.github`, `doc-site`,
  `modeled-information-format.github.io`, `research-harness-console`,
  `design-patterns-for-ai` and `gdlc-sandbox`.
- **Docs folders differ.** Five repositories have all four Diataxis folders
  (tutorials, how-to, reference, explanation), seven have some, six have none.
- **Sites run different framework versions.** Astro 6.4 to 7.5 and Starlight
  0.40 to 0.43.
- **The brand rules are in no repository.** They exist only as the `mif-brand`
  skill in one maintainer's workspace, so no contributor or check can read
  them.
- **The written rules that do exist disagree with practice.** The
  `project-standards` plugin in `claude-code-plugins` states a decision record
  folder, a tutorial folder name and a README shape that differ from what `MIF`
  does.

A reader moving between two MIF sites sees two different products. A contributor
has no page that says what the style is, and no check tells them when they break
it.

## Principle

The standard is inherited, not invented. Each rule below is written down from
what `MIF` and the existing sites already do. Where existing repositories
disagree with each other, the owner picked one existing practice. Where the
existing practice has a gap, such as light-theme accents, the rule improves it.
The result is then applied to every repository.

## Goals & Success Metrics

- All 20 org repositories pass one shared style check on their default branch.
- One version of `mif-brand.css` exists; every site's copy is byte-identical to
  the canonical file at the commit that site last synced.
- Every public repository with documentation publishes it on a branded site: 13
  branded sites after this work. Today there are 11 sites, 10 of them branded.
- One `STYLE-GUIDE.md` in `.github` is the only place the rules are stated, and
  the org docs site publishes it.
- Decision records live at `docs/adr/ADR-NNN-title.md`, in Structured MADR
  format, in every repository that has them.

## Users / Personas

- **Reader of the docs sites**: an engineer or architect evaluating MIF, who
  moves between the spec site, the org docs and project sites and expects one
  product.
- **Contributor**: opens a pull request against any org repository and needs to
  know the style rules and be told by a check, not a reviewer, when one is
  broken.
- **Maintainer**: the sole owner of the org, who changes the brand in one place
  and expects every site to follow.
- **Coding agent**: works in one repository at a time from a task list and needs
  rules it can verify mechanically.

## Requirements

### 1. Visual brand

1.1 The `.github` repository SHALL hold one canonical `mif-brand.css`, the brand
tokens, the logo and the favicon.

1.2 The canonical `mif-brand.css` SHALL define dark-theme values on `:root` and
light-theme overrides on `:root[data-theme='light']`, taken from the brand
tokens.

1.3 WHEN a repository builds a site, the site SHALL load a copy of
`mif-brand.css`, and the repository SHALL record the commit of the canonical
file the copy was taken from. The copy SHALL be byte-identical to the canonical
file at that commit.

1.4 Site source files other than `mif-brand.css` SHALL NOT contain a hard-coded
hex color; they SHALL reference a CSS custom property.

1.5 Every site SHALL use the chevron-M logo and favicon, except `structured-madr`,
which SHALL keep its own name, domain and logo and apply requirement 1.3.

1.6 Every repository README SHALL open as the `MIF` README does: the social
preview image, the project name as the title, then the badge row. For
`structured-madr` the image SHALL be its own.

1.7 WHEN the canonical `mif-brand.css` changes, a workflow in `.github` SHALL
open a pull request in each unarchived site repository that updates the copy
and the recorded commit.

### 2. Voice and wording

2.1 Site and README prose SHALL spell out "Modeled Information Format" on first
use in a document and write `MIF` after that.

2.2 Site and README prose SHALL NOT contain the banned words listed in the style
guide.

2.3 Prose about MIF SHALL say "bundle" and SHALL NOT say "vault", except where
it names an Obsidian folder as such.

### 3. Site structure

3.1 Every site SHALL be built with Astro and Starlight at one pinned version
pair, the same in every repository. The org landing page in `.github` is the
one exception: it stays a single hand-written page under requirement 3.5.

3.2 Every site's sidebar SHALL contain the "MIF ecosystem" group linking the org
root, the specification and the sibling sites.

3.3 IF a site's home page uses the splash template, THEN the page SHALL carry
the ecosystem links as hero actions, since that template shows no sidebar.

3.4 The public repositories `obsidian-plugin` and `mnemonic` SHALL each publish a Starlight site built from their existing `docs/` folder.

3.5 The org landing page in `.github` SHALL take its colors, type and spacing
from the brand tokens.

### 4. Repository files and lint

4.1 Every repository SHALL contain the root files `MIF` has: `README.md`,
`CONTRIBUTING.md`, `SECURITY.md`, `LICENSE`, `CHANGELOG.md` and a markdownlint
configuration. It SHALL also contain `.editorconfig`, which `mif-rs` and
`mnemonic` have and `MIF` gains.

4.2 WHERE a repository has no `LICENSE`, it SHALL gain the MIT license. This
applies to the six repositories named in the problem statement, private ones
included. An existing license SHALL NOT be changed.

4.3 The private repository `mif-repo-template` SHALL meet requirements 1.6, 2.x,
4.x, 6.x and 7.4, and 5.x for any decision record it holds, and SHALL NOT gain
a site.

4.4 The `.editorconfig` and markdownlint configuration SHALL be the same in
every repository, copied from `.github`.

### 5. Decision records

5.1 Every repository that has decision records SHALL keep them at
`docs/adr/ADR-NNN-kebab-title.md`, numbered in sequence from 001. This is the
file naming `MIF` uses, in the folder most repositories use.

5.2 Decision records SHALL be in Structured MADR format and pass the
`structured-madr` validator.

5.3 WHEN a decision record moves, every link to it in the same repository SHALL
be updated in the same pull request.

### 6. Docs folder layout

6.1 Every repository with documentation SHALL arrange it in the four Diataxis
folders, named exactly `tutorials`, `how-to`, `reference` and `explanation`.

6.2 A repository SHALL NOT contain an empty Diataxis folder; a folder is created
when the first document of that kind exists.

### 7. Style check in CI

7.1 The `.github` repository SHALL provide a reusable `style-gate` workflow.

7.2 WHEN a pull request is opened, the `style-gate` workflow SHALL fail IF a
copy of `mif-brand.css` differs from the canonical file at its recorded commit,
a hard-coded hex color appears in a site source file other than `mif-brand.css`,
a banned word appears, a decision record sits outside the
`docs/adr` or is misnamed, a Diataxis folder has another name, or a file
required by 4.1 is missing.

7.3 WHEN the `style-gate` workflow fails, it SHALL name the file, the line and
the rule broken.

7.4 Every repository SHALL call the `style-gate` workflow on pull requests, with
every action pinned to a commit SHA.

7.5 The hex color check SHALL NOT read the brand tokens file, SVG and image
assets, or build output such as a committed `dist/`.

7.6 The `style-gate` check SHALL be a required check on every public
repository. On the three private repositories it SHALL run on pull requests and
SHALL NOT be required, since the org's plan has no branch protection for
private repositories.

### 8. Written style guide

8.1 The `.github` repository SHALL hold `STYLE-GUIDE.md`, stating every rule in
sections 1 to 6, and the org docs site SHALL publish it.

8.2 The `mif-brand` skill SHALL move into the `.github` repository unchanged,
with its tokens, brand reference and assets, and `STYLE-GUIDE.md` SHALL link to
it for exact values.

8.3 No other document SHALL restate a style rule; it SHALL link to
`STYLE-GUIDE.md`.

8.4 WHERE the `project-standards` plugin states a rule that differs from
`STYLE-GUIDE.md`, the plugin and its audit SHALL be changed to agree.

### 9. Delivery

9.1 Every change SHALL be made in a git worktree on a branch cut from a freshly
fetched default branch and SHALL reach the default branch through a pull request.

9.2 IF a repository is archived, THEN it SHALL be unarchived, changed by pull
request, redeployed if it has a site, and archived again. An archived
repository is held to the standard as of that pull request and is exempt from
requirement 1.7 until it is next unarchived.

9.3 A pull request SHALL pass the repository's own existing checks before it is
merged.

9.4 WHEN a pull request changes a site, the site SHALL be built from the branch
and served on the maintainer's machine at the same base path the live site
uses, and the maintainer SHALL see it there, before the pull request is
approved.

## Scope & Non-Goals

- **In scope:** all 20 repositories in the org. Active: `.github`, `MIF`,
  `doc-site`, `modeled-information-format.github.io`, `claude-code-plugins`,
  `mif-docs-plugin`, `ontologies`, `mif-rs`, `mif-retrieval`, `mif-release`,
  `structured-madr`, `obsidian-plugin`, `mnemonic`, `mif-repo-template`,
  `design-patterns-for-ai`, `gdlc-sandbox`. Archived: `gdlc`,
  `research-harness-template`, `research-harness-console`, `design-system`.
- **Non-goals:**
  - `mnemonic-vscode`, which exists only on the maintainer's machine and is not
    an org repository.
  - Changing the brand itself: colors, type, logo and voice rules stay as they
    are.
  - The `project-standards` rules outside this document's nine sections, such
    as its CI, testing and language rules.
  - Replacing the Structured MADR name, domain or logo.
  - Rewriting documentation content beyond what the wording rules require.
  - A site for any private repository.
  - Code style inside source files (Rust, Python, TypeScript formatting).
  - Publishing the brand as an npm package.

## Milestones

- **M1: the plan.** This document and its task list merged in `.github`.
- **M2: the shared standard.** The `mif-brand` skill, canonical stylesheet,
  `STYLE-GUIDE.md`, `style-gate` workflow and a decision record for them,
  merged in `.github`.
- **M3: sites that already carry the brand.** `MIF`, `doc-site`,
  `claude-code-plugins`, `mif-docs-plugin`, `ontologies`, `mif-rs`,
  `mif-retrieval`, `mif-release`.
- **M4: `structured-madr`.**
- **M5: new sites.** `obsidian-plugin`, `mnemonic`.
- **M6: repositories without a site.** `modeled-information-format.github.io`,
  `mif-repo-template`, `design-patterns-for-ai`, `gdlc-sandbox`.
- **M7: archived repositories.** `gdlc`, `research-harness-template`,
  `research-harness-console`, `design-system`.
- **M8: the check is required.** `style-gate` added to branch protection in
  every public repository.

Each milestone is merged before the next starts.

## Open Questions

- Which Astro and Starlight version pair is the pinned one? The newest pair in
  use today is Astro 7.5 with Starlight 0.43.
- `design-patterns-for-ai` is an Obsidian bundle with its own `STYLE-BRIEF.md`.
  Does the org style guide replace that file or sit beside it?
- `research-harness-console` and `design-system` have no Diataxis docs and no
  site. Is requirement 6.1 met there by a `docs/` folder with whatever documents
  exist, or do they need new documents?
