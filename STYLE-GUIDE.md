# MIF style guide

This is the style standard for every repository and website in the
`modeled-information-format` org. It covers the Modeled Information Format
(MIF) brand, the wording, the shape of a site, the files a repository holds,
decision records and the docs folders.

The standard is inherited. Each rule is written down from what the `MIF`
repository and the existing sites already do, and each rule names the
repository it comes from. Where repositories disagreed, the owner picked one
existing practice on 2026-12-23.
[ADR-014](docs/adr/ADR-014-org-style-standard.md) records those choices and
what they cost.

This page is the only place the rules are stated. Other documents link here.

## How to read this guide

- A rule applies to every org repository unless the rule names an exception.
- "Site" means a documentation website built from a repository.
- "Checked by" says what enforces a rule: the `style-gate` workflow, another
  workflow, or review. A rule checked by review has no automatic check.
- Exact brand values are not on this page. Follow the links in section 1.

## 1. Visual brand

### Where the brand lives

The brand is held once, in this repository. Read these files for any exact
value. Do not copy a value out of them into another document.

| File | What it holds |
| --- | --- |
| [`brand/skill/SKILL.md`](brand/skill/SKILL.md) | The working summary: color roles, type, spacing, voice, logo rules |
| [`brand/skill/references/BRAND.md`](brand/skill/references/BRAND.md) | The full brand reference: name, voice, logo usage |
| [`brand/skill/references/tokens.json`](brand/skill/references/tokens.json) | Every color, type step, space and radius, dark and light |
| [`brand/skill/assets/`](brand/skill/assets/) | The chevron-M logo, the favicon and the social preview image |
| [`brand/mif-brand.css`](brand/mif-brand.css) | The canonical stylesheet for sites |

### The stylesheet

`brand/mif-brand.css` is the canonical stylesheet. It maps the brand tokens
onto Starlight theme variables. Dark values sit on `:root`. Light overrides
sit on `:root[data-theme="light"]`.

Each site holds a copy and a lock file beside it.

| Item | Rule |
| --- | --- |
| Copy path | `src/styles/mif-brand.css`, or `site/src/styles/mif-brand.css` when the site lives under `site/` |
| Copy content | Byte-identical to `brand/mif-brand.css` at the commit the lock file names |
| How it loads | Through the Starlight `customCss` option |
| Lock file path | `mif-brand.css.lock`, in the same folder as the copy |
| Lock file format | JSON, four fields, shown below |

```json
{
  "source": "modeled-information-format/.github",
  "path": "brand/mif-brand.css",
  "commit": "<40-char sha>",
  "sha256": "<hex digest of the file>"
}
```

`commit` is the commit of this repository the copy was taken from. `sha256` is
the SHA-256 digest of the copied file.

Never edit a copy. Change `brand/mif-brand.css` here, and the sync workflow
updates each site. See [How stylesheet copies are
updated](#how-stylesheet-copies-are-updated).

Inherited from: every existing site loads `src/styles/mif-brand.css` through
`customCss`, starting with `MIF`. The light-theme accents come from
`mif-retrieval`, the only site whose copy carried them. The lock file is new.

Checked by: `style-gate`.

### Color in site source files

No site source file other than `mif-brand.css` contains a hard-coded hex
color. Use `var(--mif-*)` or `var(--sl-*)`.

A home page that draws the hero mark inline uses the `.mif-hero` classes the
stylesheet defines, so the mark follows the theme.

Inherited from: `mif-retrieval`, whose home page mark is drawn with classes
and variables. The brand skill states the same rule.

Checked by: `style-gate`. The check reads the tracked files under `src/` and
`site/src/`. Where `src/content/docs` or `site/src/content/docs` is a tracked
symbolic link to a folder in the same repository, such as `docs/`, it reads
that folder as site content too, and reports a finding at the file's real
path. A link that points outside the repository fails the check. The check
does not read the brand tokens file, SVG and image assets, or build output
such as a committed `dist/`.

A site may also track links inside its content folder, at any depth: a link
to a folder, such as `site/src/content/docs/adr` to `docs/adr`, or a link to
one file. The check follows each link to the tracked folder or file it leads
to in the same repository and reads that. A finding names the real path of
the file, once, however many links lead to it. A link that leaves the
repository, loops, or leads to nothing that is tracked fails the check, and
the gate does not open it. The banned-word check treats these links the same
way, and the brand stylesheet check treats a linked copy or lock file so.

In Markdown and MDX, a hex value in a fenced code block or in an inline code
span (`` `#34D3E8` ``) is data and is not flagged, so a reference page can
document colors. A hex value in a style attribute, a `<style>` block, an SVG
or HTML attribute, or bare prose is flagged. In MDX, a value in a template
literal inside a JSX expression, such as ``color={`#34D3E8`}``, is flagged
too: that is code the page runs, not a code span. The expression may run over
several lines, up to the next blank line.

The check reads a code span on one line only. A span opens with a run of one
or more backticks and closes at the next run of exactly that length on the
same line. A run with no partner on its line is plain text and hides nothing.
So keep a code span that holds a hex value on one line: a value in a span
that wraps onto the next line is reported.

Three more things the check does with a span:

- A tag named in a span, such as `` `<style>` ``, is text the page shows. It
  opens no style or script block.
- A `style` attribute is looked for in the line as written. A quoted
  `style="..."` that holds a hex value is flagged, between backticks or not.
- A backslash before a backtick changes nothing: the backtick still opens or
  closes a span.

A style or script block opens at a `<style` or `<script` tag and closes at
its closing tag. The tag name must be whole, so `<StyleSwatch>` opens nothing,
and a tag closed on its own line with `/>` opens nothing.

### Logo and favicon

Every site uses the chevron-M logo and favicon from the skill's assets.

| Item | Existing practice |
| --- | --- |
| Logo | `src/assets/logo-dark.svg` and `src/assets/logo-light.svg`, set in the Starlight `logo` option with `replacesTitle: true` |
| Favicon | `public/favicon.svg`, the same file as the skill's `assets/favicon.svg` |

In light theme the header logo and the org landing page logo are the mark in
one dark ink. The two-color mark is not placed on a light background there.

Inside a home page illustration the chevron-M mark keeps its two colors in
light theme, darkened by the stylesheet.

Inherited from: `MIF`. The one-ink rule is the brand reference's. The
two-color mark inside an illustration is what the home pages of `MIF`,
`doc-site`, `claude-code-plugins` and `mif-docs-plugin` do.

Exception: `structured-madr` keeps its own name, its own domain (smadr.dev)
and its own logo. It uses the canonical stylesheet like every other site.

Checked by: review.

### README opening

Every README opens as the `MIF` README does, in this order:

1. The social preview image, centered, with alt text that says what the image
   shows.
2. The project name as the H1.
3. The badge row.

```markdown
<p align="center">
  <img src=".github/social-preview.png" width="860"
       alt="What the image shows, in one or two sentences.">
</p>

# project-name

[![CI](...)](...)
[![License](...)](...)
```

The image is the 1280 by 640 social preview card kept at
`.github/social-preview.png` in each repository. For `structured-madr` the
image is its own.

Inherited from: `MIF`.

Checked by: review.

## 2. Voice and wording

### Voice

Write in the brand voice. The rules and their reasons are in the voice
sections of [`SKILL.md`](brand/skill/SKILL.md) and
[`BRAND.md`](brand/skill/references/BRAND.md). In short: short
declarative sentences, precise nouns defined once, no vendor language, and
the cost of a choice stated plainly.

Checked by: review.

### The name

Spell out "Modeled Information Format" on first use in a document. Write
`MIF`, in uppercase, after that.

Inherited from: `MIF`, and the brand reference.

Checked by: review.

### Banned words

Site and README prose does not contain these terms. This table is the one
place they are written out.

| Term | Checked by |
| --- | --- |
| `revolutionary` | `style-gate` |
| `next-gen data` | `style-gate` |
| `AI-ready` | `style-gate` |
| `seamless` | `style-gate` |
| `frictionless` | `style-gate` |
| `single source of truth`, as a slogan with nothing concrete under it | Review |

The machine-readable list the check reads is
[`brand/banned-words.txt`](brand/banned-words.txt).

Inherited from: the voice section of the brand skill.

### Bundle

A set of MIF documents is a "bundle". Do not call it a `vault`. The one
exception is an Obsidian folder named as such, since `vault` is Obsidian's own
word for it.

Inherited from: `MIF`, whose README and specification say "bundle".

Checked by: review.

## 3. Site structure

### Framework versions

Every site is built with Astro 7.5.3 and Starlight 0.43.4. Both are pinned
exactly in `package.json`: no caret, no tilde, no range.

```json
{
  "dependencies": {
    "@astrojs/starlight": "0.43.4",
    "astro": "7.5.3"
  }
}
```

Inherited from: `mif-retrieval`, `claude-code-plugins` and `ontologies`, which
already pin exact versions.

Checked by: review.

### The "MIF ecosystem" sidebar group

Every site's sidebar ends with a group labeled `MIF ecosystem`. It links the
org root, the org docs, each sibling site and the specification. A site leaves
out its own entry.

| Label | Link |
| --- | --- |
| MIF home | `https://modeled-information-format.github.io/` |
| Ecosystem docs | `https://modeled-information-format.github.io/docs/` |
| mif-rs | `https://modeled-information-format.github.io/mif-rs/` |
| mif-release | `https://modeled-information-format.github.io/mif-release/` |
| mif-retrieval | `https://modeled-information-format.github.io/mif-retrieval/` |
| mif-docs | `https://modeled-information-format.github.io/mif-docs-plugin/` |
| Ontology corpus | `https://modeled-information-format.github.io/ontologies/` |
| Plugin marketplace | `https://modeled-information-format.github.io/claude-code-plugins/` |
| mnemonic | `https://modeled-information-format.github.io/mnemonic/` |
| MIF for Obsidian | `https://modeled-information-format.github.io/obsidian-plugin/` |
| Structured MADR | `https://smadr.dev/` |
| Specification (mif-spec.dev) | `https://mif-spec.dev/` |

Labels are sentence case, except a project's own name, which is written as
the project writes it. Links end with a slash. A site may add an entry of its
own after these, as `ontologies` does for the ontology registry. A retired
project has no row: `research-harness-template` is archived and is not
listed.

When a new site is published, it gains a row here, in the same pull request
as its card on the org landing page. Every other site gains the entry at its
next change, or through a follow-up pull request. Until then that site's
group is short of the newest rows. The `mnemonic` and `MIF for Obsidian` rows
were added on 2026-12-24.

Inherited from: `mif-retrieval`, whose group is the fullest, and the same
group on `doc-site`, `mif-rs`, `mif-release`, `mif-docs-plugin`, `ontologies`,
`claude-code-plugins`, `structured-madr` and `MIF`.

Checked by: review.

### Splash home pages

A home page that uses the Starlight `splash` template shows no sidebar. The
ecosystem group is invisible there. Such a page carries the ecosystem links in
`hero.actions`, after the page's own actions:

```yaml
hero:
  actions:
    - text: MIF home
      link: https://modeled-information-format.github.io/
      icon: external
      variant: minimal
    - text: Specification
      link: https://mif-spec.dev/
      icon: external
      variant: minimal
```

Inherited from: `mif-retrieval` and `mif-release`, which carry both links.

Checked by: review.

### The org landing page

The org landing page, `index.html` in this repository, is the one exception to
the framework rule. It stays a single hand-written page. It takes its colors,
type and spacing from the brand tokens.

Checked by: review.

### Which repositories have a site

A public repository with documentation publishes it on a site. A private
repository has no site.

## 4. Repository files and lint

Every repository holds these files at its root.

| File | Rule | Inherited from |
| --- | --- | --- |
| `README.md` | Opens as section 1 says | `MIF` |
| `CONTRIBUTING.md` | Present | `MIF` |
| `SECURITY.md` | Present | `MIF` |
| `LICENSE` | MIT where the repository has none. An existing license is never changed. | `MIF`, which is MIT |
| `CHANGELOG.md` | Present | `MIF` |
| `.editorconfig` | Copied from this repository | `mif-rs` and `mnemonic` |
| markdownlint configuration | Copied from this repository | `MIF` |

The `.editorconfig` and the markdownlint configuration are the same in every
repository. The canonical copies are in the [`brand/`](brand/) folder of this
repository. Copy them. Do not adjust a copy.

Checked by: `style-gate` fails when a required file is missing. It does not
check what a file says, which license a `LICENSE` holds, or whether a lint
configuration matches the canonical copy. Those are checked by review.

### Markdown lint

markdownlint applies to new and changed files. An accepted decision record is
not reformatted to satisfy it.

Line length is not limited. The canonical configuration turns `MD013` off.

Inherited from: `MIF`, whose configuration turns `MD013` off and whose
accepted records are left as they were written.

Checked by: review.

## 5. Decision records

| Item | Rule | Inherited from |
| --- | --- | --- |
| Folder | `docs/adr/` | `doc-site`, `mif-rs`, `mif-docs-plugin`, `obsidian-plugin` and this repository |
| File name | `ADR-NNN-kebab-title.md` | `MIF` |
| Number | Three digits, in sequence from `001` | `MIF` |
| Format | Structured MADR | `structured-madr` |
| Validation | The `structured-madr` action, with `path` set to `docs/adr` and `pattern` set to `ADR-*.md` | `structured-madr` |

A full path looks like `docs/adr/ADR-007-github-raw-urls-for-schema-ids.md`.

The `pattern` input matters: the action's default, `**/*.md`, also reads the
folder's `README.md` and fails it as a record.

A record that moves keeps its number. Every link to it in the same repository
is updated in the same pull request.

Checked by: `style-gate` fails when a decision record sits outside `docs/adr`
or is misnamed. The format is checked by the `structured-madr` action, not by
`style-gate`. Links from other repositories to a moved record are not checked.

## 6. Docs folder layout

Documentation under `docs/` is arranged in the four Diataxis folders. The
names are exact.

| Folder | Holds |
| --- | --- |
| `docs/tutorials/` | Lessons that teach by doing |
| `docs/how-to/` | Steps to reach one goal |
| `docs/reference/` | Facts to look up |
| `docs/explanation/` | Background and reasons |

`tutorials` is plural. No repository holds an empty Diataxis folder. A folder
is created when its first document exists.

Inherited from: `doc-site`, `mif-retrieval` and `mif-docs-plugin`, which have
all four folders under these names.

### Links in a site's content folder

A site may publish a folder through a tracked link, such as
`site/src/content/docs/how-to` leading to `docs/how-to`. The link's name is
the URL segment the site publishes, so a link to a folder is named as a
folder is. These names are wrong for a folder and for a link:

| Wrong name | Right name |
| --- | --- |
| `tutorial` | `tutorials` |
| `how-tos`, `howto`, `guides` | `how-to` |
| `concepts`, `explanations` | `explanation` |
| `references` | `reference` |

A link to the decision records is named `adr`. `decisions` and `adrs` are
wrong names for it.

Inherited from: `mif-release`, whose site links `tutorials`, `how-to`,
`reference`, `explanation` and `adr` under these names.

### Exceptions

`MIF` keeps its existing documents flat in `docs/`, such as
`docs/okf-conformance.md`. Its specification cites them by path.

`mif-rs` keeps `docs/references/errors/`. That folder is the published
address of its RFC 9457 problem types,
`https://modeled-information-format.github.io/mif-rs/references/errors/<slug>/v1`,
which is live and compiled into released binaries. Its site serves that
address through the link `site/src/content/docs/references`, which leads to
`docs/references`. The exception covers that folder and that one link, in
that repository only. Any other file under `docs/references/` there fails,
and so does the same link in another repository. The exception is defined in
`brand/style-gate.sh` in this repository.

Checked by: `style-gate` fails when a Diataxis folder has another name, such
as `tutorial`, `guides` or `references`, when a tracked link to a folder has
one of the wrong names above, or when one of the four folders holds no
document. It reads `docs/` and a site's `src/content/docs/`, and judges the
folders and links directly under them. A link that leads to one file is not
judged. It does not check that a document sits in the right folder. That is
checked by review.

### Plans and specs

A repository keeps its plan and spec documents in `docs/specs/<topic>/` or in
`docs/plans/<topic>/`. Both are accepted.

Inherited from: `mif-retrieval`, which uses `docs/specs/<topic>/`, and this
repository, which uses `docs/plans/<topic>/`.

Checked by: review.

## How the rules are checked

This repository provides a reusable workflow, `style-gate`. Every repository
calls it on pull requests, with every action pinned to a commit SHA.

The calling job grants `contents: read` and `actions: read`, and names the
reusable workflow by its full commit SHA. The reference is written on the
`uses:` line itself, in one piece. It is not folded onto the next line with
`uses: >-`.

```yaml
jobs:
  style-gate:
    permissions:
      contents: read
      actions: read
    uses: modeled-information-format/.github/.github/workflows/reusable-style-gate.yml@<40-char sha>
```

The commit a caller pins is the commit of the rules it runs: the gate script
is taken from the same commit as the workflow. A caller pins the commit of
the merge that last changed the gate. This guide does not name that commit,
since nothing would keep the name true. To find it, in a clone of this
repository:

```bash
git log -1 --format=%H origin/main -- brand/style-gate.sh \
  brand/banned-words.txt .github/workflows/reusable-style-gate.yml
```

A rule added to the gate after the commit a caller pins reaches that
repository when its caller is pinned to a later commit of this repository's
default branch.

Checked by: the org `pin-check` workflow fails a reference that is not a full
commit SHA. It reads a reference on the `uses:` line and one folded onto the
next line alike. That the reference is on the `uses:` line is checked by
review.

`style-gate` fails a pull request when any of these is true. Each failure
names the file, the line and the rule broken.

| Check | Fails when |
| --- | --- |
| Stylesheet copy | A copy of `mif-brand.css` differs from the canonical file at the commit its lock file names, or that commit is not on this repository's default branch |
| Hex colors | A hard-coded hex color appears in a site source file other than `mif-brand.css`, including pages reached through a `src/content/docs` link or a link inside that folder; fenced code and code spans in Markdown are exempt |
| Banned words | A term from `brand/banned-words.txt` appears |
| Decision records | A record sits outside `docs/adr`, or is misnamed |
| Docs folders | A Diataxis folder, or a tracked link to a folder, has a wrong name, or a Diataxis folder is empty |
| Required files | A file from section 4 is missing |

| Repository kind | Status of the check |
| --- | --- |
| Public | Required. A pull request cannot merge while it fails. |
| Private (`mif-repo-template`, `design-patterns-for-ai`, `gdlc-sandbox`) | Runs on pull requests. Not required, since the org's plan has no branch protection for private repositories. |

### What is not checked automatically

These rules have no automatic check. A reviewer checks them.

- The logo and favicon a site uses.
- The README opening.
- The brand voice, the first-use spelling of the name, and "bundle".
- The banned slogan in the last row of the banned words table.
- The Astro and Starlight versions.
- The "MIF ecosystem" sidebar group and the splash page hero actions.
- The org landing page's use of the tokens.
- The content of required files, and whether the lint configurations match
  the canonical copies.
- Whether a document is in the right Diataxis folder, and where plans and
  specs are kept.
- Whether new and changed Markdown passes markdownlint.
- Links from one repository to a file that moved in another.
- Whether a caller writes the gate reference on the `uses:` line.
- Whether a site's page that publishes this guide matches it. The sync
  workflow keeps that page current; see [How the style guide page is
  updated](#how-the-style-guide-page-is-updated).

## How stylesheet copies are updated

1. Change `brand/mif-brand.css` in this repository, by pull request.
2. When the change reaches the default branch, a workflow in this repository
   opens a pull request in each unarchived site repository.
3. That pull request replaces the copy and rewrites `mif-brand.css.lock` with
   the new `commit` and `sha256`.
4. The site repository's own checks and `style-gate` run on it. Merge it, then
   redeploy the site.

An archived repository is skipped. Its copy stays at the commit its lock file
names until the repository is next unarchived.

Between step 1 and step 4 a site shows the earlier brand. The lock file says
which one. To check a copy by hand:

```bash
shasum -a 256 src/styles/mif-brand.css
```

The digest matches the `sha256` field of the lock file beside it.

## How the style guide page is updated

The org docs site publishes this guide as a reference page, built from
`doc-site` at `docs/reference/style-guide.md`. The page is not a byte copy of
this file. It has three parts:

1. The page's own frontmatter. The site owns it, and the sync never changes
   it.
2. A note that names the commit of this repository the text is from.
3. This guide, without its title line, and with each relative link made an
   absolute link to this repository on github.com. A relative image goes to
   the file's raw address.

So a link in this guide is written relative to the repository root, such as
`brand/mif-brand.css`, or as an anchor or a full URL. The build of the page
stops, and names the line, on an address it cannot make absolute: one that
starts with `/`, one with a `..` part, a relative `href` or `src` in HTML, or
a reference-style link definition with a relative target.

A lock file sits beside the page, `docs/reference/style-guide.md.lock`. It has
the same four fields as a stylesheet lock.

```json
{
  "source": "modeled-information-format/.github",
  "path": "STYLE-GUIDE.md",
  "commit": "<40-char sha>",
  "sha256": "<hex digest of STYLE-GUIDE.md at that commit>"
}
```

`sha256` is the digest of `STYLE-GUIDE.md` at `commit`, not of the page. To
check a lock by hand, in a clone of this repository:

```bash
git show <commit>:STYLE-GUIDE.md | shasum -a 256
```

The page is updated the way a stylesheet copy is:

1. Change `STYLE-GUIDE.md` in this repository, by pull request.
2. When the change reaches the default branch, the sync workflow rebuilds the
   page in each unarchived repository whose default branch holds
   `docs/reference/style-guide.md.lock`, and rewrites the lock.
3. It opens one pull request per repository, on the same branch as a
   stylesheet sync. When both are out of date, the one pull request carries
   both.
4. Merge it, then redeploy the site.

Never edit the page's text. A page edited by hand no longer matches what the
guide gives, and the next sync puts it back. `style-gate` does not check the
page.

A repository opts in by committing the lock file beside an existing page. The
script that builds the page is
[`brand/style-guide-page.sh`](brand/style-guide-page.sh).
