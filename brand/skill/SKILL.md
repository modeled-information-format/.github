---
name: mif-brand
description: >-
  Applies the MIF (Modeled Information Format) brand — the "one artifact, two
  readers" design system (dark palette with two co-equal accents, machine-cyan
  and human-amber; system sans/mono typography; spacing/radii tokens; a
  legible, vendor-neutral voice & tone; and the chevron-M logo) — to any
  artifact that should carry its look and feel. Use this whenever building or
  styling something for MIF: websites, landing pages, READMEs, docs, slide
  decks, diagrams, social/preview images, dashboards, schemas, email, or any UI;
  whenever choosing colors, fonts, or spacing for it; and whenever writing copy
  in its voice. Reach for it even when the user doesn't say "brand" — if the
  work is for MIF and has a visual or written surface, apply this skill so the
  result is on-brand.
---

# MIF brand

The brand exists to make one promise legible: **the same artifact a person reads
and a parser reads is the same artifact — no translation, no drift.** Every
choice below serves it — a near-black field carrying two co-equal accents,
machine-cyan (the structure a parser reads) and human-amber (the meaning a person
reads), meeting on a single point without blurring. Apply it so any MIF artifact
— visual or written — reads as one system.

> One model, read the same by a person and a parser — no translation, no drift.

The authoritative values live in [`references/tokens.json`](references/tokens.json)
(every color, type step, space, radius — dark and light) and the full brand
bible in [`references/BRAND.md`](references/BRAND.md) (name rationale, complete
voice guidance, logo rules). The logo mark is [`assets/logo.svg`](assets/logo.svg)
(also slug-named [`assets/mif.svg`](assets/mif.svg)); a mark-only favicon is
[`assets/favicon.svg`](assets/favicon.svg). **Read those files when you need an
exact value or the full reasoning** — this page is the working distillation.

## How to apply tokens (don't hard-code hex)

The system is token-first for a reason: one source of truth means a brand change
is a data edit, not a hunt-and-replace. When the artifact supports it (web, CSS,
anything themeable), **emit the tokens as CSS custom properties and reference
`var(--…)` everywhere** rather than pasting hex codes. `references/tokens.json`
flattens predictably: `color.machine.base` → `--color-machine-base`,
`color.human.base` → `--color-human-base`, `spacing.4` → `--space-4`,
`radius.md` → `--radius-md`. Put the dark values on `:root` and the light
overrides (the `light` block in the JSON) on `:root[data-theme='light']`, and set
`color-scheme` per theme so native UI follows. For artifacts that can't carry
variables (a static PNG, a slide master, a python-pptx deck), read the literal
values from the JSON and apply them directly — but the JSON is still the source
you copy from.

## Color — two readers, two accents

MIF has **two co-equal brand accents**, because duality is the concept:

- **Machine-cyan** — the structure a parser reads (delimiters, keys, types). The
  primary interactive accent: links, focus rings, primary CTAs.
- **Human-amber** — the meaning a person reads (the legible value). The emphasis
  accent: highlighted values, the human-facing read, selected state.

They **meet, they never blur** — no gradient between them, no third mixed hue.
`valid`-green and `invalid`-red are *semantic state colors* (schema validation),
used sparingly and never as a third brand color. Holding that line is what keeps
the two accents meaning something.

**Dark theme (default — the brand lives here):**

| Role | Token | Hex |
|---|---|---|
| Page field (void → base) | `color-background-void` / `-base` | `#0A0D13` / `#0E121B` |
| Elevated surface / well | `color-background-elevated` / `-overlay` | `#151B27` / `#1C2433` |
| Borders (subtle→strong) | `color-border-subtle`/`-default`/`-strong` | `#222C3C` / `#2E3A4D` / `#3C4B63` |
| Text (primary→muted) | `color-text-primary`/`-secondary`/`-muted` | `#E8EEF6` / `#AEBCCF` / `#7C8AA0` |
| **Machine (cyan)** | `color-machine-base` / `-strong` | **`#34D3E8`** / `#1BB6CC` |
| **Human (amber)** | `color-human-base` / `-strong` | **`#F5B642`** / `#E09E2B` |
| Valid (semantic) | `color-valid-base` | `#34C77B` |
| Invalid (semantic) | `color-invalid-base` | `#FF5C6C` |

**Light theme** (`light` block in the JSON): near-white field (`#F8FAFD`), dark
text (`#0E121B`), accents darkened for AA contrast on white — machine `#0B7488`,
human `#8A5E00`, valid `#0F8A5C`, invalid `#C6303F`. Use it when a light surface
is required; the default and identity are dark.

## Typography

- **Sans (prose/UI):** `ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, Helvetica, Arial, sans-serif`
- **Mono (the wordmark, code, document fragments, field names, and any value a reader could copy and parse):** `ui-monospace, "SF Mono", "JetBrains Mono", "Fira Code", Menlo, Consolas, monospace`

For a text format the monospace is doing brand work, not just code formatting — it
signals "this is real, you can read and parse it." Use it for the wordmark,
keys, types, and document fragments. Sizes follow a 1.25 modular scale
(`type-fontSize-xs`…`-5xl`); headings are tight (`letterSpacing -0.02em`), body
line-height ~1.6.

## Spacing & shape

4px base unit (`space-1`=0.25rem … `space-10`=8rem); lean on generous, structured
vertical rhythm — the layout should itself feel **ordered and legible**, a
demonstration of the format's own values. Radii: `sm` 4px, `md` 8px, `lg` 16px,
`xl` 24px, `full` 9999px.

## Voice & tone — the part most brands skip

The reader arrived because a format failed them concretely: a schema so
machine-optimized no human could read the payload, or so loose no parser could
trust it; a "standard" that was one vendor's export; a round-trip that silently
dropped a field. Write to a competent engineer or architect who wants the meaning
to survive the trip and does not want to be sold to. Full guidance in
[`references/BRAND.md`](references/BRAND.md); the load-bearing rules:

- **Show the same data read two ways.** Pair a concept with a concrete fragment a
  person reads *and* how the parser resolves it. The duality is the product;
  demonstrate it, don't assert it.
- **Be the example.** MIF values legibility, so the copy must be legible — short
  declarative sentences, real structure, no throat-clearing. Hard-to-read prose
  undercuts the claim.
- **Precise nouns, defined once.** schema, model, namespace, ontology, field,
  type, validation, round-trip, vendor-neutral, conformant — use the real terms,
  link them the first time, never dumb them down.
- **Vendor-neutral, no hype.** The format belongs to no one; avoid platform and
  lock-in language. State what MIF does and let the example carry it.
- **Honest about cost.** Declaring a model up front is more work than dumping
  loose JSON; say so and call the explicitness the feature.
- **Banned:** "revolutionary," "next-gen data," "AI-ready," "seamless,"
  "frictionless," and "single source of truth" as a slogan with nothing concrete
  under it.

Write the acronym `MIF` uppercase; spell **Modeled Information Format** on first
use, then `MIF`.

## Logo

The mark is a **chevron "M"** — two halves meeting at one point. The left half
(machine-cyan) and the right half (human-amber) descend to a shared vertex marked
by a small light node: the single artifact both readers converge on. It reads as
the letter M (for MIF) and as two readers facing one structure. Use
[`assets/logo.svg`](assets/logo.svg) (full lockup) or the favicon mark. A
ready-made **GitHub social-preview card** (1280×640, the OG ratio) lives at
[`assets/social-preview.svg`](assets/social-preview.svg) / `.png` — dark field,
the mark, the wordmark, the promise line, and the two-reader chips — upload it
under a repo's *Settings → Social preview* (there is no API for that field).

- Default: machine-cyan left half, human-amber right half, light vertex node, on
  a dark field.
- One-color: entire mark + wordmark in `#E8EEF6` on dark, or `#0A0D13` on a light
  surface — in one ink the duality is carried by the geometry alone.
- **Don't** swap the accents to non-brand hues, add a third, blend the two halves
  with a gradient or fill the seam (they meet, they do not merge — it is
  load-bearing meaning), apply gradients/bevels/shadows, or rotate/stretch it.
  Keep clear space ≥ the mark's height; don't render the full lockup below ~120px
  wide (use the mark alone).
- When embedding in themeable UI, prefer **inlining** the SVG with
  `fill`/`stroke="var(--color-…)"` so it adapts to light/dark instead of
  vanishing.

## Applying across artifact types

- **Web / UI / landing pages:** token CSS variables + `var(--…)`; dark default
  with a light-theme override; machine-cyan for interactive/structure, human-amber
  for emphasis/values; mono for code and fragments; generous spacing.
- **Markdown / READMEs / docs:** brand voice in the prose; mono for field names,
  types, and document fragments; if the doc system themes (e.g. Starlight), map
  these tokens onto its theme variables rather than fighting it.
- **Slides / PDFs / images:** pull literal hex/type from the JSON; dark field,
  the two accents kept distinct, valid/invalid only for genuine schema state; the
  chevron-M mark for identity.
- **Diagrams:** dark background; machine-cyan for the parser/structure path,
  human-amber for the human/meaning path, the two meeting at the shared artifact;
  green for valid/conformant, red for invalid/lossy — semantics, not decoration.

When in doubt on an exact value or the reasoning behind a rule, open
`references/tokens.json` or `references/BRAND.md` — they are the source of truth
this skill distills.
