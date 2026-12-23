---
id: b4212413-f5b8-48c0-b157-014b4abc71a1
type: procedural
created: '2026-12-23T22:27:23Z'
modified: '2026-12-23T22:27:23Z'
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

Every repository task ends with the same three steps, written once here:

- **Gate:** run the repository's own checks and the `style-gate` workflow.
- **PR:** push the branch and open a pull request.
- **Merge:** merge after review; redeploy the site if the repository has one.

## M1: the plan

- [ ] 1. Merge this plan in `.github`
  - [ ] 1.1 Add `docs/plans/style-alignment/prd.md` and `tasks.md`
  - [ ] 1.2 Link both from `docs/README.md`
  - _Requirements: 9.1_

## M2: the shared standard

- [ ] 2. Build the standard in `.github`
  - [ ] 2.1 Move the `mif-brand` skill in unchanged, with its tokens, brand
        reference and assets
  - [ ] 2.2 Merge the four versions of `mif-brand.css` into one canonical file
        with dark values and light overrides
  - [ ] 2.3 Decide the pinned Astro and Starlight version pair; write one
        decision record for it, the copied stylesheet, the `docs/adr` location
        and the folder names
  - [ ] 2.4 Add the canonical `.editorconfig` and markdownlint configuration
  - [ ] 2.5 Write `STYLE-GUIDE.md` covering PRD sections 1 to 6, each rule
        written down from what `MIF` and the existing sites do
  - [ ] 2.6 Write the reusable `style-gate` workflow with its six checks, each
        reporting file, line and rule
  - [ ] 2.7 Test `style-gate` against one passing and one failing fixture per
        check
  - [ ] 2.8 Restyle the org landing page `index.html` from the tokens
  - [ ] 2.9 Bring `.github`'s own files, decision records and docs folders into
        line and call `style-gate` on its pull requests
  - _Requirements: 1.1, 1.2, 3.5, 4.2, 5.1, 7.1, 7.2, 7.3, 8.1, 8.2_

## M3: sites that already carry the brand

Each task in this milestone has the same sub-tasks:

- replace `mif-brand.css` with the canonical copy and remove hard-coded hex
  colors from other site files;
- move to the pinned Astro and Starlight versions;
- check the "MIF ecosystem" sidebar group and, on a splash home page, the hero
  links;
- apply the wording rules to site and README prose;
- add the missing required files and the canonical lint configuration;
- open the README as `MIF`'s opens;
- move decision records to `docs/adr/ADR-NNN-kebab-title.md` and fix links;
- arrange `docs/` in the four Diataxis folders, with `tutorials` plural;
- call `style-gate` on pull requests.

- [ ] 3. `doc-site`
  - [ ] 3.1 The sub-tasks above
  - [ ] 3.2 Publish `STYLE-GUIDE.md` from `.github` as a reference page
  - _Requirements: 1.3, 1.4, 1.5, 1.6, 2.1, 2.2, 2.3, 3.1, 3.2, 3.3, 4.1, 4.2,
    5.1, 5.2, 5.3, 6.1, 7.4, 8.1, 8.2_

- [ ] 4. `MIF`
  - [ ] 4.1 The sub-tasks above; released schema snapshots are not edited
  - [ ] 4.2 Move the root `adr/` folder to `docs/adr/`, keep every record's
        number, and fix links to them in this and other repositories
  - [ ] 4.3 Add `.editorconfig`
  - _Requirements: 1.3 to 1.6, 2.1 to 2.3, 3.1 to 3.3, 4.1, 4.2, 5.1 to 5.3,
    6.1, 7.4_

- [ ] 5. `claude-code-plugins`
  - [ ] 5.1 The sub-tasks above
  - [ ] 5.2 Change the `project-standards` skills and audit to agree with
        `STYLE-GUIDE.md`: `docs/adr/ADR-NNN-kebab-title.md`, `tutorials`, and
        the README opening; update its tests and evals
  - _Requirements: as task 4, and 8.4_

- [ ] 6. `mif-docs-plugin`
  - _Requirements: as task 4_

- [ ] 7. `ontologies`
  - [ ] 7.1 The sub-tasks above
  - [ ] 7.2 Bring the `feat/starlight-site` worktree branch into line or retire
        it, since it shares this repository
  - _Requirements: as task 4_

- [ ] 8. `mif-rs`
  - _Requirements: as task 4_

- [ ] 9. `mif-retrieval`
  - [ ] 9.1 The sub-tasks above; its inline hero mark styles move into the
        canonical file in task 2.2, so no local additions remain
  - _Requirements: as task 4_

## M4: structured-madr

- [ ] 10. `structured-madr`
  - [ ] 10.1 Add the canonical `mif-brand.css`; keep the Structured MADR title,
        domain and logo
  - [ ] 10.2 Add the "MIF ecosystem" sidebar group and hero links
  - [ ] 10.3 Move to the pinned versions and rebuild the committed `dist/`
  - [ ] 10.4 Required files, lint configuration, Diataxis folders, `style-gate`
  - _Requirements: 1.3, 1.4, 1.5, 2.2, 3.1, 3.2, 3.3, 4.1, 4.2, 5.1, 5.2, 6.1,
    7.4_

## M5: new sites

Each task adds a Starlight site under `site/`, built from the existing `docs/`
folder, with the canonical stylesheet, logo, ecosystem links and a Pages deploy
workflow whose actions are pinned to commit SHAs.

- [ ] 11. `mif-release`
  - [ ] 11.1 Add the site; reconcile with the existing `deploy.yml`
  - [ ] 11.2 Required files, lint configuration, `style-gate`; rename
        `docs/decisions` to `docs/adr` and `tutorial` to `tutorials`
  - _Requirements: 1.3 to 1.6, 2.1 to 2.3, 3.1 to 3.4, 4.1, 4.2, 5.1 to 5.3,
    6.1, 7.4_

- [ ] 12. `obsidian-plugin`
  - [ ] 12.1 Add the site; set the repository homepage to the new site
  - [ ] 12.2 Required files, lint configuration, `style-gate`; rename the
        decision records to `ADR-NNN` and `tutorial` to `tutorials`
  - _Requirements: as task 11_

- [ ] 13. `mnemonic`
  - [ ] 13.1 Arrange `docs/` in Diataxis folders, then add the site
  - [ ] 13.2 Move `docs/adrs` to `docs/adr`, rename the records to `ADR-NNN`
        and convert them to Structured MADR
  - [ ] 13.3 Required files, lint configuration, `style-gate`
  - _Requirements: as task 11_

## M6: repositories without a site

- [ ] 14. `modeled-information-format.github.io`
  - [ ] 14.1 README, required files, lint configuration, `style-gate`
  - [ ] 14.2 Confirm the composed site picks up the restyled landing page and
        the new project sites
  - _Requirements: 1.6, 2.1 to 2.3, 4.1, 4.2, 7.4_

- [ ] 15. `mif-repo-template`
  - [ ] 15.1 README, wording, required files, lint configuration, Diataxis
        folders, `style-gate`, in the template's own files and in the files it
        renders
  - _Requirements: 4.3_

- [ ] 16. `design-patterns-for-ai`
  - [ ] 16.1 README, wording, required files, lint configuration, decision
        records at `docs/adr`, `style-gate`
  - [ ] 16.2 Apply the answer to the `STYLE-BRIEF.md` open question
  - _Requirements: 1.6, 2.1 to 2.3, 4.1, 4.2, 5.1 to 5.3, 6.1, 7.4_

- [ ] 17. `gdlc-sandbox`
  - [ ] 17.1 README, required files, lint configuration, `style-gate`
  - _Requirements: 1.6, 2.1 to 2.3, 4.1, 4.2, 7.4_

## M7: archived repositories

Each task starts by unarchiving the repository and ends by archiving it again.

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
  - [ ] 20.2 README, wording, required files, lint configuration, `style-gate`;
        the app's interface colors come from the brand tokens
  - [ ] 20.3 Archive
  - _Requirements: 1.4, 1.6, 2.1 to 2.3, 4.1, 4.2, 6.1, 7.4, 9.2_

- [ ] 21. `design-system`
  - [ ] 21.1 Unarchive
  - [ ] 21.2 README, wording, required files, lint configuration, `style-gate`;
        component colors come from the brand tokens
  - [ ] 21.3 Archive
  - _Requirements: 1.4, 1.6, 2.1 to 2.3, 4.1, 4.2, 6.1, 7.4, 9.2_

## M8: the check is required

- [ ] 22. Require `style-gate`
  - [ ] 22.1 Add `style-gate` to the required checks in every active
        repository's branch protection
  - [ ] 22.2 Confirm all 20 default branches pass it
  - [ ] 22.3 Remove every worktree and branch this plan created
  - _Requirements: 7.4, 9.3_
