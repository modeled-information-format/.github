# Code spans

Two backticks around a JSX example: ``color={`#34D3E8`}``, shown as data.

Two backticks and spaces, to show a backtick: `` `#34D3E8` ``.

Three backticks inside a sentence: ```#f5b642```, and four: ````#e8eef6````.

```#0a0d13``` at the start of a line is a code span too, not a fence.

A span that `opens on one line and holds #34d3e8
on the next` closes inside the same paragraph.

A longer span, ``three lines with a ` inside
color: #f5b642;
and the end``, is one span.

An unmatched `` run is plain text, and the span `#34d3e8` after it is still a span.

An escaped backtick, \`, opens nothing, so `#f5b642` after it is a span.

A tag named in a span, `<style>`, opens no style block.

So `#e8eef6` on a later line is still data, and so is `<script>` and `#0e121b`.

An attribute shown whole in a span is data: `style="color: #111827"`.
