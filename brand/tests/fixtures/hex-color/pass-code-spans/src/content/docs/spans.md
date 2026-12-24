# Code spans

Two backticks around a JSX example: ``color={`#34D3E8`}``, shown as data.

Two backticks and spaces, to show a backtick: `` `#34D3E8` ``.

Three backticks inside a sentence: ```#f5b642```, and four: ````#e8eef6````.

```#0a0d13``` at the start of a line is a code span too, not a fence.

An unmatched `` run is plain text, and the span `#34d3e8` after it is still a span.

An unmatched ` run is plain text, and the span ``#f5b642`` after it is still a span.

A tag named in a span, `<style>`, opens no style block.

So `#e8eef6` on a later line is still data, and so is `<script>` and `#0e121b`.

A closing tag named in a span, `</style>`, and `#34d3e8` after it.
