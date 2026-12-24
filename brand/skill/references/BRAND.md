# MIF — Brand Guidelines

The brand exists to make one promise legible: **the same artifact a person reads
and a parser reads is the same artifact — no translation, no drift.** Everything
here — the name, the voice, the two co-equal accents (machine-cyan and
human-amber) meeting on a near-black field — serves that promise.

## Name rationale

**MIF — Modeled Information Format.** Three plain words, each doing exact work.

- **Modeled** — the information carries an explicit model (a declared schema and
  namespace), not freeform text a machine has to guess at. The structure is
  stated up front, so a parser resolves it the same way a person does. Declared,
  not inferred.
- **Information** — the payload is *meaning*, not bytes. MIF carries what a thing
  is — its fields, types, and relationships — in a form both readers can resolve
  to the same value. Vendor-neutral by design: no system owns the meaning.
- **Format** — a concrete, text-first encoding both readers agree on. Not a
  framework, not a database, not an API — a format you open in an editor and
  parse in code, and get the same answer.

Write the acronym **`MIF`** in uppercase. Spell it **Modeled Information Format**
(title case) on first use in any document, then `MIF` thereafter. The wordmark is
set in monospace — the signal that this is real text you can read, paste, and
parse, not a logo to admire.

## The promise in one line

> One model, read the same by a person and a parser — no translation, no drift.

Short form (tagline): **Written once. Read by both.**

## The two readers — why two accents

attested-delivery (the org's release backbone) holds a strict single-accent
discipline. MIF deliberately inverts it, because duality *is* the concept. There
are two brand accents, co-equal, and the discipline is keeping them distinct:

- **Machine-cyan** (`#34D3E8`) — the structure a parser reads: delimiters, keys,
  types, the wire form. Also the primary interactive accent (links, focus).
- **Human-amber** (`#F5B642`) — the meaning a person reads: the legible value,
  the field that matters to someone. The emphasis accent.

They **meet, they never blur.** No gradient between them, no third mixed hue, no
muddy midpoint. The mark shows them converging on a single point — the one
artifact — without merging. Hold that line and the pairing keeps meaning
something; mix them and it reads as decoration.

## Voice & tone — writing for an engineer tired of ambiguity

The reader arrived because a format failed them in a specific way: a schema so
machine-optimized no human could read the payload, or so loose no parser could
trust it; a "standard" that was one vendor's export; a round-trip through three
systems that silently dropped a field. Write to a competent engineer or architect
who wants the meaning to survive the trip and does not want to be sold to.

### Principles

1. **Show the same data read two ways.** Whenever you can, pair a concept with a
   concrete fragment a person reads *and* note how the parser resolves it. The
   duality is the product; demonstrate it instead of asserting it.
2. **Be the example.** MIF values legibility, so the copy must be legible: short
   declarative sentences, real structure, no throat-clearing. Prose that is hard
   to read undercuts the whole claim.
3. **Precise nouns, defined once.** schema, model, namespace, ontology, field,
   type, validation, round-trip, vendor-neutral, conformant. Use the real terms
   and link them the first time. Never soften them into "magic."
4. **Vendor-neutral, no hype.** The format belongs to no one. Avoid the language
   of platforms and lock-in. State what MIF does and let the example carry it.
5. **Honest about cost.** Declaring a model up front is more work than dumping
   loose JSON. Say so, and call the explicitness the feature — it is the reason
   both readers agree.

### Do

- "A field a person can read and a parser can resolve to the same value."
- "Declare the model once; both readers follow it."
- "Round-trips without losing a field. Here is the before and after."

### Don't

- "Revolutionary next-gen data." / "AI-ready." / "Seamless and frictionless."
- "The single source of truth" as a slogan with nothing concrete under it.
- Claiming MIF removes all ambiguity. It removes *specific, named* ambiguities —
  undeclared types, vendor-specific encodings, lossy conversions.

## Logo usage

The mark is a **chevron "M"** — two halves meeting at one point. The left half
(machine-cyan) and the right half (human-amber) descend to a shared vertex marked
by a small node: the single artifact both readers converge on. It reads as the
letter **M** (for MIF) and as two readers facing one structure.

**Clear space.** Keep padding of at least the height of the mark on all sides.
Never crowd the wordmark.

**Minimum size.** Do not render the full lockup below 120px wide. Below that, use
the chevron mark alone (it stays legible to ~20px).

**Color.**

- Default: machine-cyan left half (`#34D3E8`), human-amber right half
  (`#F5B642`), light node (`#E8EEF6`) at the vertex, wordmark `MIF` in
  `#E8EEF6`, on a dark background (`#0A0D13`–`#151B27`).
- One-color: the entire mark and wordmark in `#E8EEF6` on dark, or `#0A0D13` on
  a light surface, when a single ink is required. In one color the duality is
  carried by the geometry alone.

### Logo don'ts

- Don't swap the two accents to non-brand hues, or add a third.
- Don't blend the two halves with a gradient or fill the seam — they meet, they
  do not merge. The clean convergence is load-bearing meaning.
- Don't apply bevels, drop shadows, or outlines to the mark.
- Don't rotate, stretch, or condense it.
- Don't place the default two-color mark on a light or low-contrast background —
  the brand lives on dark. On light, use the one-color `#0A0D13` lockup.

## Color, type & spacing

All visual values are defined once in [`tokens.json`](./tokens.json) and consumed
as CSS custom properties — no hand-copied hex codes.

- **Two-accent discipline.** Machine-cyan and human-amber are the two brand
  accents; keep them distinct and never blurred. `valid`-green and `invalid`-red
  are semantic state colors (schema validation) used sparingly — never
  decoratively, never as a third brand accent.
- **Type.** System sans for prose, monospace for the wordmark, code, document
  fragments, field names, and any value the reader could copy and parse. For a
  text format the monospace is doing brand work: "this is real, you can read it."
- **Spacing.** A 4px base unit; generous, structured vertical rhythm. The layout
  should feel ordered and legible — a demonstration of the format's own values.
