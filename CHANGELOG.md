# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- **[Style gate]**: in the hex-color rule, a `<style>` or `<script>` tag
  named inside a code span opens no style or script block. The style guide
  names `<style>` in a span, so the gate read the rest of the published style
  guide page as a style block and failed it on ``color={`#34D3E8`}``. In that
  state it also missed a bare hex value in prose.
- **[Style gate]**: hex-color reads a code span on one line: a run of
  backticks, closed by the next run of exactly that length on the same line.
  A span after an unmatched run on the same line is now read as a span. A
  span never crosses a line, so a value in a span that wraps is reported.
- **[Style gate]**: hex-color no longer passes these. A page with CRLF line
  endings: a fenced block never closed, so nothing after it was read. A fence
  opened on a list-marker line, such as `- ```css`: its closing line opened a
  fence, so nothing after it was read. An element whose name starts with
  `style` or `script`, such as `<StyleSwatch />`, and a self-closed
  `<script ... />`: each put the rest of the page in style or script mode. In
  MDX, a template literal on a later line of a JSX expression: the
  expression is now followed across lines, up to the next blank line.
- **[CI]**: the reusable `pin-check` workflow reads a reference folded onto
  the line after `uses: >-`, `uses: >`, `uses: |` or a bare `uses:`, and
  judges it as it judges one on the `uses:` line: a full 40-character commit
  SHA, with `./` paths and digest-pinned containers exempt. Such a reference
  was never checked. A folded value with a second line, or with no line under
  it, fails.
- **[CI]**: `pin-check` reads more spellings in a YAML file: a quoted key, a
  key with a space before the colon, a one-line flow mapping, and a value with
  no `@`, such as `docker://alpine:3.8`, which now fails. One pair of quotes
  around a value is taken off, and the ref is everything after the first `@`.
  A value that is a YAML anchor, alias or tag, and a quoted value that does
  not end on its line, fail. A `uses` key that holds a list or a mapping is
  not a reference and is not judged. A scan folder that is missing or empty
  fails. The workflow's header says what is read and what is not.
- **[Style gate]**: the docs-folders rule judges the name of a tracked link
  to a folder directly under `docs/` or a site's content folder, as it judges
  a folder's. A link named `tutorial`, `how-tos`, `howto`, `guides`,
  `concepts`, `explanations` or `references` fails, and so does a link named
  `decisions` or `adrs`: the link to the decision records is named `adr`. The
  `mif-rs` exception now also covers its link
  `site/src/content/docs/references`, while it leads to `docs/references`, in
  that repository only. A wrong-named link whose target leaves the repository
  or leads to nothing tracked is reported too, once.
- **[Style gate]**: the hex-color, banned-word and docs-folders rules read
  site pages reached through a tracked `src/content/docs` link, such as a
  repository's `docs/` folder. A link that points outside the repository
  fails the check. In Markdown, a hex value in an inline code span is data
  and is not flagged; a tracker number such as `Discussion #151372` is not
  read as a color.
- **[Style guide]**: decision records are validated with `pattern` set to
  `ADR-*.md`, so the `README.md` beside them is not read as a record.
- **[Style gate]**: the docs-folders rule fails a folder named `references`.
  The Diataxis folder is `reference`.
- **[Style gate]**: one stated exception to that rule: `mif-rs` keeps
  `docs/references/errors/`, the published address of its RFC 9457 problem
  types. It is defined in the gate, for that repository and that folder only;
  the repository is known from `GITHUB_REPOSITORY` in CI and from the `origin`
  remote in a local run.
- **[Style gate]**: a tracked file that is a symbolic link is no longer
  opened through the link. Its target is worked out from the link text. A
  link to a tracked file of the same repository is read, and a finding names
  the real path of that file. A link that leaves the repository, loops, or
  leads to no tracked file fails the check and is never opened. This covers
  the hex-color, banned-word and brand-css-copy rules.
- **[Style gate]**: the hex-color and banned-word rules follow folder links
  inside a site's content folder, at any depth, such as
  `site/src/content/docs/adr` to `docs/adr`. The pages behind such a link
  were not read. A file reached by more than one link is reported once.
- **[Style gate]**: in MDX, a hex value in a template literal inside a JSX
  expression, such as ``color={`#34D3E8`}``, is flagged. A Markdown inline
  code span is still data.
- **[Style gate]**: the gate reads bytes (`LC_ALL=C`), so a multibyte
  character beside a match, such as the en dash in `(#140–#144)`, no longer
  stops BSD awk with exit code 2.
- **[Style gate]**: the gate runs on a subfolder of a repository that tracks
  a `src/content/docs` link. It exited with code 128.
- **[Style gate]**: the docs-folders rule checks a linked content folder that
  lies under `docs/`, such as `docs/site`, as a docs root of its own.

### Added

- **[Landing page]**: cards for `mnemonic` and MIF for Obsidian, the two
  sites published on 2026-12-24. The org profile lists both with their sites.
- **[Style guide]**: rows for `mnemonic` and MIF for Obsidian in the "MIF
  ecosystem" table. Every other site gains the two entries at its next
  change or through a follow-up pull request.
- **[Tests]**: the page built from the real `STYLE-GUIDE.md` must pass the
  gate, as Markdown and as MDX, and must fail with one bare hex value added.
- **[Tests]**: hex-color is compared with the gate as it was at commit
  `38b76e2`, kept at `brand/tests/baseline/`. Over every hex-color fixture,
  a finding the earlier gate reported may be lost only if
  `brand/tests/baseline/hex-color-drops.allow` names it with its reason.
- **[Brand]**: the `mif-brand` skill at `brand/skill/`, moved in
  unchanged with its tokens (`references/tokens.json`), brand reference
  (`references/BRAND.md`) and logo, favicon and social preview assets.
- **[Brand]**: the canonical Starlight stylesheet `brand/mif-brand.css`, one
  file merged from the four versions found on the org's sites, with dark values
  on `:root` and light overrides on `:root[data-theme='light']`.
- **[Docs]**: `STYLE-GUIDE.md`, the one place the org style rules are stated:
  visual brand, voice and wording, site structure, repository files and lint,
  decision records and docs folder layout.
- **[Docs]**: ADR-014, the decision record for the pinned Astro and Starlight
  versions, the copied stylesheet, the `docs/adr` location and the Diataxis
  folder names.
- **[CI]**: the reusable `style-gate` workflow, which checks a repository
  against the style guide and names the file, line and rule for each failure.
- **[CI]**: the `brand-sync` workflow, which opens a pull request in each
  unarchived site repository when the canonical stylesheet changes.
- **[CI]**: `brand-sync` also keeps a site's style guide page current. When
  `STYLE-GUIDE.md` changes, it rebuilds `docs/reference/style-guide.md` and
  the `style-guide.md.lock` beside it in each unarchived repository that holds
  that lock, in the same pull request as a stylesheet sync. The page keeps its
  own frontmatter. `brand/style-guide-page.sh` builds the page: it makes each
  relative link and image address absolute, and stops on one it cannot. A
  page that cannot be built does not hold back the stylesheet sync; the step
  fails after the stylesheet pull request is opened. A kept lock is checked
  against `STYLE-GUIDE.md` at its commit.
- **[Tests]**: tests for the page builder and for the script inside
  `pin-check.yml`, run by `brand/tests/run.sh`.
- **[Lint]**: the canonical `.editorconfig` and `.markdownlint.json` at the
  root, with identical copies under `brand/` for other repositories to copy.
- **[Repo]**: the MIT `LICENSE` and this changelog.

### Changed

- **[Style guide]**: section 6 states the rule for links in a site's content
  folder. The section on checks says that a caller writes the gate reference
  on the `uses:` line. A new section says how the style guide page is
  updated.
- **[Style guide]**: the section on checks says a caller pins the commit of
  the merge that last changed the gate, and gives the command that finds it.
  It no longer names a commit, which nothing kept true.
- **[Docs]**: the task list ticks task 11 (`structured-madr`) and the merged
  sub-tasks of tasks 12 (`obsidian-plugin`) and 13 (`mnemonic`). It adds the
  open sub-tasks: converting the `obsidian-plugin` records to Structured
  MADR, and the two new entries on every other site's sidebar.
- **[Docs]**: `docs/README.md` and `docs/adr/README.md` link to pages that
  exist: the `MIF` records at `docs/adr/`, and the docs site's `how-to` and
  `explanation` sections. `docs/onboarding/RUNBOOK.md` no longer lists three
  repositories that do not exist. The task list ticks the tasks that are
  merged.
- **[Style guide]**: states five decisions. `MIF` keeps its existing documents
  flat in `docs/`, since its specification cites them by path. Plans and
  specs go in `docs/specs/<topic>/` or `docs/plans/<topic>/`. markdownlint
  applies to new and changed files, and accepted decision records are not
  reformatted for it. Line length is not limited. Inside a home page
  illustration the chevron-M mark keeps its two colors in light theme; the
  one-ink rule covers the header logo and the landing page logo.
- **[Site]**: the org landing page `index.html` takes every color, font,
  spacing step and radius from the brand tokens, follows the visitor's light or
  dark preference, shows a focus ring on every link, and moves nothing for a
  visitor who asks for reduced motion.
- **[Docs]**: `README.md` opens as the `MIF` README does: social preview image,
  title, then the badge row.
