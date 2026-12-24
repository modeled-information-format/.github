---
id: b4212413-f5b8-48c0-b157-014b4abc71a1
type: procedural
created: '2026-12-23T22:27:23Z'
modified: '2026-12-24T14:00:00Z'
namespace: spec/kiro/tasks/org-style
title: 'Tasks: Org-wide MIF style alignment'
tags:
  - kiro
  - tasks
  - brand
  - style
temporal:
  '@type': TemporalMetadata
  validFrom: '2026-12-23T00:00:00Z'
  ttl: P3M
  recordedAt: '2026-12-23T22:27:23Z'
provenance:
  '@type': Provenance
  sourceType: agent_inferred
  trustLevel: high_confidence
relationships:
  - type: derived-from
    target: /docs/plans/style-alignment/prd.md
ontology:
  '@type': OntologyReference
  id: mif-docs
  version: 1.0.0
  uri: https://mif-spec.dev/ontologies/mif-docs
entity:
  name: Org-wide MIF style alignment
  entity_type: task-plan
---


# Tasks: Org-wide MIF style alignment

Requirement numbers refer to the [PRD](./prd.md). Tasks run top to bottom. Each
numbered task is one pull request in one repository, made in its own worktree
and merged before the next milestone starts. Tasks 3 to 21 are each done by one
agent working in one repository.

A ticked task is merged on the default branch of its repository. The ticks
were last checked against each default branch on 2026-12-24. Sub-tasks 12.4
and 13.4 are done by the pull request that ticks them.

Every repository task starts and ends with the same steps, written once here:

- **Audit:** fetch the remote and read the default branch as it is now, not a
  local clone. Report anything this list gets wrong before changing a file.
- **Gate:** run the repository's own checks and the `style-gate` workflow.
- **PR:** push the branch and open a pull request.
- **Preview:** if the repository has a site, build it from the branch and serve
  it locally at the live site's base path. The owner looks at it there before
  the pull request is approved.
- **Merge:** merge after review and the owner's approval; redeploy the site if
  the repository has one.

## M1: the plan

- [x] 1. Merge this plan in `.github`
  - [x] 1.1 Add `docs/plans/style-alignment/prd.md` and `tasks.md`
  - [x] 1.2 Link both from `docs/README.md`
  - _Requirements: 9.1_

## M2: the shared standard

- [x] 2. Build the standard in `.github`
  - [x] 2.1 Move the `mif-brand` skill in unchanged, with its tokens, brand
        reference and assets
  - [x] 2.2 Merge the four versions of `mif-brand.css` found on the eleven
        sites into one canonical file with dark values and light overrides
  - [x] 2.3 Write one decision record for the pinned versions (Astro 7.5.3,
        Starlight 0.43.4), the copied stylesheet, the `docs/adr` location and
        the folder names
  - [x] 2.4 Add the canonical `.editorconfig` and markdownlint configuration
  - [x] 2.5 Write `STYLE-GUIDE.md` covering PRD sections 1 to 6, each rule
        written down from what `MIF` and the existing sites do
  - [x] 2.6 Write the reusable `style-gate` workflow with its six checks, each
        reporting file, line and rule; the hex color check skips the tokens
        file, SVG and image assets, and build output
  - [x] 2.7 Test `style-gate` against one passing and one failing fixture per
        check
  - [x] 2.8 Write the sync workflow that opens a copy pull request in each
        unarchived site repository when the canonical stylesheet changes
  - [x] 2.9 Restyle the org landing page `index.html` from the tokens; it stays
        one hand-written page
  - [x] 2.10 Bring `.github`'s own files and docs folders into line, add the
        MIT `LICENSE`, and call `style-gate` on its pull requests
  - _Requirements: 1.1, 1.2, 1.7, 3.5, 4.2, 4.4, 5.1, 7.1, 7.2, 7.3, 7.5, 8.1,
    8.2_

## M3: sites that already carry the brand

Each task in this milestone has the same sub-tasks:

- replace `mif-brand.css` with the canonical copy, record the commit it came
  from, and remove hard-coded hex colors from other site source files;
- move to the pinned Astro and Starlight versions;
- check the "MIF ecosystem" sidebar group and, on a splash home page, the hero
  links;
- apply the wording rules to site and README prose;
- open the README as `MIF`'s opens;
- add the missing required files and the canonical lint configuration;
- move decision records to `docs/adr/ADR-NNN-kebab-title.md` and fix links;
- arrange `docs/` in the four Diataxis folders, with `tutorials` plural;
- call `style-gate` on pull requests.

- [x] 3. `doc-site`
  - [x] 3.1 The sub-tasks above
  - [x] 3.2 Publish `STYLE-GUIDE.md` from `.github` as a reference page
  - [x] 3.3 Add the MIT `LICENSE`
  - _Requirements: 1.3, 1.4, 1.5, 1.6, 2.1, 2.2, 2.3, 3.1, 3.2, 3.3, 4.1, 4.2,
    4.4, 5.1, 5.2, 5.3, 6.1, 7.4, 8.1, 8.3_

- [x] 4. `MIF`
  - [x] 4.1 The sub-tasks above; released schema snapshots are not edited
  - [x] 4.2 Move the root `adr/` folder to `docs/adr/`, keep every record's
        number, and fix links to them in this and other repositories
  - [x] 4.3 Add `.editorconfig`
  - _Requirements: 1.3 to 1.6, 2.1 to 2.3, 3.1 to 3.3, 4.1, 4.4, 5.1 to 5.3,
    6.1, 7.4_

- [x] 5. `claude-code-plugins`
  - [x] 5.1 The sub-tasks above
  - [x] 5.2 Change the `project-standards` skills and audit to agree with
        `STYLE-GUIDE.md`: `docs/adr/ADR-NNN-kebab-title.md`, `tutorials`, and
        the README opening; update its tests and evals
  - _Requirements: as task 4, and 8.4_

- [x] 6. `mif-docs-plugin`
  - [x] 6.1 The sub-tasks above
  - [x] 6.2 Stop describing mif-docs as only a Claude Code plugin in its
        README and site; it is a documentation skill suite
  - [x] 6.3 Document the `mif-mcp` server as a way to get the skills: it
        delivers them over the MCP skills extension to any MCP client. Correct
        the pages that call it an optional add-on with six tools
  - _Requirements: as task 4_

- [ ] 7. `ontologies`
  - [x] 7.1 The sub-tasks above; rename `docs/decisions` to `docs/adr` and
        `tutorial` to `tutorials`
  - [x] 7.2 Bring the `feat/starlight-site` worktree branch into line or retire
        it, since it shares this repository
  - [ ] 7.3 Convert the four records in `docs/adr` to Structured MADR. They
        were moved and renamed in 7.1 and still carry their earlier
        frontmatter, so requirement 5.2 is not met yet
  - _Requirements: as task 4_

- [x] 8. `mif-rs`
  - [x] 8.1 The sub-tasks above
  - _Requirements: as task 4_

- [x] 9. `mif-retrieval`
  - [x] 9.1 The sub-tasks above; its inline hero mark styles move into the
        canonical file in task 2.2, so no local additions remain
  - _Requirements: as task 4_

- [x] 10. `mif-release`
  - [x] 10.1 The sub-tasks above, on the site it already has under `site/`;
        rename `docs/decisions` to `docs/adr` and `tutorial` to `tutorials`
  - _Requirements: as task 4_

## M4: structured-madr

- [x] 11. `structured-madr`
  - [x] 11.1 Replace `mif-brand.css` with the canonical copy and record its
        commit; keep the Structured MADR title, domain and logo
  - [x] 11.2 Check the "MIF ecosystem" sidebar group and add the hero links
  - [x] 11.3 Move to the pinned versions and rebuild the committed `dist/`
  - [x] 11.4 Required files, lint configuration, `style-gate`; rename
        `docs/decisions` to `docs/adr` and the site's `guides` to `how-to`
  - _Requirements: 1.3, 1.4, 1.5, 1.6, 2.2, 3.1, 3.2, 3.3, 4.1, 4.4, 5.1, 5.2,
    5.3, 6.1, 7.4_

## M5: new sites

Each task adds a Starlight site under `site/`, built from the existing `docs/`
folder, with the canonical stylesheet, logo, ecosystem links and a Pages deploy
workflow whose actions are pinned to commit SHAs.

- [ ] 12. `obsidian-plugin`
  - [x] 12.1 Add the site; set the repository homepage to the new site
  - [x] 12.2 Required files, lint configuration, `style-gate`; rename the
        decision records to `ADR-NNN` and `tutorial` to `tutorials`
  - [ ] 12.3 Convert the two records in `docs/adr` to Structured MADR. They
        were renamed in 12.2 and still carry their earlier frontmatter, so
        requirement 5.2 is not met yet
  - [x] 12.4 In `.github`: add the "MIF for Obsidian" card to the org landing
        page and its row to the ecosystem table in `STYLE-GUIDE.md`
  - [ ] 12.5 Add the "MIF for Obsidian" entry to the "MIF ecosystem" group of
        every other site, at each site's next change or in a follow-up pull
        request
  - _Requirements: 1.3 to 1.6, 2.1 to 2.3, 3.1 to 3.4, 4.1, 4.4, 5.1 to 5.3,
    6.1, 7.4_

- [ ] 13. `mnemonic`
  - [x] 13.1 Arrange `docs/` in Diataxis folders, then add the site
  - [x] 13.2 Move `docs/adrs` to `docs/adr`, rename the records to `ADR-NNN`
        and convert them to Structured MADR
  - [x] 13.3 Required files, lint configuration, `style-gate`
  - [x] 13.4 In `.github`: add the "mnemonic" card to the org landing page
        and its row to the ecosystem table in `STYLE-GUIDE.md`
  - [ ] 13.5 Add the "mnemonic" entry to the "MIF ecosystem" group of every
        other site, at each site's next change or in a follow-up pull request
  - _Requirements: as task 12_

## M6: repositories without a site

- [ ] 14. `modeled-information-format.github.io`
  - [ ] 14.1 README, required files with the MIT `LICENSE`, lint
        configuration, `style-gate`
  - [ ] 14.2 Confirm the composed site picks up the restyled landing page and
        the new project sites
  - _Requirements: 1.6, 2.1 to 2.3, 4.1, 4.2, 4.4, 7.4_

- [ ] 15. `mif-repo-template`
  - [ ] 15.1 README, wording, required files, lint configuration, Diataxis
        folders, `style-gate`, in the template's own files and in the files it
        renders
  - [ ] 15.2 Move any decision record it holds to `docs/adr`
  - _Requirements: 4.3_

- [ ] 16. `design-patterns-for-ai`
  - [ ] 16.1 README, wording, required files with the MIT `LICENSE`, lint
        configuration, decision records at `docs/adr`, `style-gate`
  - [ ] 16.2 Apply the answer to the `STYLE-BRIEF.md` open question
  - _Requirements: 1.6, 2.1 to 2.3, 4.1, 4.2, 4.4, 5.1 to 5.3, 6.1, 7.4_

- [ ] 17. `gdlc-sandbox`
  - [ ] 17.1 README, required files with the MIT `LICENSE`, lint
        configuration, `style-gate`
  - _Requirements: 1.6, 2.1 to 2.3, 4.1, 4.2, 4.4, 7.4_

## M7: archived repositories

Each task starts by unarchiving the repository and ends by archiving it again.
The open question on docs folders for `research-harness-console` and
`design-system` is answered before this milestone starts.

- [ ] 18. `gdlc`
  - [ ] 18.1 Unarchive
  - [ ] 18.2 The M3 sub-tasks; its token-variable stylesheet is replaced by the
        canonical copy
  - [ ] 18.3 Redeploy the site, then archive
  - _Requirements: as task 4, and 9.2_

- [ ] 19. `research-harness-template`
  - [ ] 19.1 Unarchive
  - [ ] 19.2 The M3 sub-tasks, in the template's own files and in the files it
        renders
  - [ ] 19.3 Redeploy the composed site, then archive
  - _Requirements: as task 4, and 9.2_

- [ ] 20. `research-harness-console`
  - [ ] 20.1 Unarchive
  - [ ] 20.2 README, wording, required files with the MIT `LICENSE`, lint
        configuration, `style-gate`
  - [ ] 20.3 Arrange `docs/` as the answer to the open question says
  - [ ] 20.4 Archive
  - _Requirements: 1.6, 2.1 to 2.3, 4.1, 4.2, 4.4, 6.1, 7.4, 9.2_

- [ ] 21. `design-system`
  - [ ] 21.1 Unarchive
  - [ ] 21.2 README, wording, required files, lint configuration, `style-gate`
  - [ ] 21.3 Arrange `docs/` as the answer to the open question says
  - [ ] 21.4 Archive
  - _Requirements: 1.6, 2.1 to 2.3, 4.1, 4.4, 6.1, 7.4, 9.2_

## M8: the check is required

- [ ] 22. Require `style-gate`
  - [ ] 22.1 Add `style-gate` to the required checks in every unarchived public
        repository's branch protection
  - [ ] 22.2 Confirm it runs, unrequired, on pull requests in the three private
        repositories
  - [ ] 22.3 Confirm all 20 default branches pass it
  - [ ] 22.4 Remove every worktree and branch this plan created
  - _Requirements: 7.4, 7.6, 9.3_

## Follow-up: the gate

- [ ] 23. Gate: a style or script tag named in a code span opens style mode;
      fix with a differential test against the current gate
  - [ ] 23.1 A closing fence line that ends with a carriage return (CRLF) is
        not read as closing the fence
  - [ ] 23.2 A fence that opens on a list-marker line is not read as a fence
  - [ ] 23.3 A self-closed tag whose name starts with `style` or `script`,
        such as a `StyleSwatch` component or a script element with a `src`,
        opens style or script mode
  - [ ] 23.4 The banned-word rule shares the two fence faults, 23.1 and 23.2
  - [ ] 23.5 The frontmatter of an `.astro` file with CRLF line endings is
        not read as frontmatter
  - _Requirements: 7.2_

Requirements 9.1, 9.3 and 9.4 apply to every task above through the shared
Audit, Gate, PR, Preview and Merge steps.
