# Code spans that hide nothing

An unmatched `` run, then #34d3e8 in prose.

An unmatched `` run, a real `span`, then #f5b642 outside it.

A span of three, ```closed by three```, then ``#e8eef6` with runs that do not match.

A span never crosses a line: `this one opens and holds #0a0d13
and seems to close here`, so the value above is reported.

A longer run, ``three lines with
color: #f5b642;
and the end``, is not one span either.

A tag in a span, `<style>`, hides no attribute: <rect fill="#1f2937" />.

A backtick ` before a style block
<style>
.a { color: #374151; }
</style>
and one ` after it do not make the block a span.

<span style="color: `#4b5563`">An attribute that opens outside the span.</span>

An attribute shown whole in a span is still read: `style="color: #111827"`.
