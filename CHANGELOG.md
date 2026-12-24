# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- **[Style gate]**: the hex-color, banned-word and docs-folders rules read
  site pages reached through a tracked `src/content/docs` link, such as a
  repository's `docs/` folder. A link that points outside the repository
  fails the check. In Markdown, a hex value in an inline code span is data
  and is not flagged; a tracker number such as `Discussion #151372` is not
  read as a color.
- **[Style guide]**: decision records are validated with `pattern` set to
  `ADR-*.md`, so the `README.md` beside them is not read as a record.

### Added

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
- **[Lint]**: the canonical `.editorconfig` and `.markdownlint.json` at the
  root, with identical copies under `brand/` for other repositories to copy.
- **[Repo]**: the MIT `LICENSE` and this changelog.

### Changed

- **[Site]**: the org landing page `index.html` takes every color, font,
  spacing step and radius from the brand tokens, follows the visitor's light or
  dark preference, shows a focus ring on every link, and moves nothing for a
  visitor who asks for reduced motion.
- **[Docs]**: `README.md` opens as the `MIF` README does: social preview image,
  title, then the badge row.
