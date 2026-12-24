# Code spans that hide nothing

An unmatched `` run, then #34d3e8 in prose.

An unmatched `` run, a real `span`, then #f5b642 outside it.

A span of three, ```closed by three```, then ``#e8eef6` with runs that do not match.

A span `opens here
and closes here`, then #0a0d13 is outside it.

A run that opens ` in one paragraph

does not reach #0e121b in the next, ` whatever follows.

An escaped pair, \`#111827\`, is not a span.

A tag in a span, `<style>`, hides no attribute: <rect fill="#1f2937" />.

A backtick ` before a style block
<style>
.a { color: #374151; }
</style>
and one ` after it do not make the block a span.

<span style="color: `#4b5563`">An attribute that opens outside the span.</span>
