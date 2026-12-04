# 0004 — Hostile-input limits

## Context

An audit found that tag nesting bypassed `maxDepth`, the encoder and diagnostic
printer/parser recursed without bound, and the stream decoder ignored
`maxInputBytes`. The stream decoder also re-parses a partial item from its
first byte each time more bytes arrive.

## Decision

- Tags consume one level of `maxDepth` like arrays and maps.
- `CBORValueEncoder` and `Diagnostic` take a `maxDepth` defaulting to 256;
  exceeding it throws (`write` truncates to `...` to stay non-throwing, with
  `writeChecked` as the throwing form).
- The stream decoder bounds each item by `maxInputBytes`: an item larger
  than it throws, whether it arrives whole or is still incomplete.
- Later in the same review the restart-from-zero strategy was replaced: an
  `ItemScanner` keeps its place in the pending item between `next()` calls
  (open containers, tags and string chunks) and the decoder runs once, when
  the item is complete or the scanner sees an error. The scanner checks every
  error the decoder can raise inside a partial item, so errors are reported as
  soon as their bytes arrive, as before. Consumed bytes are dropped only once
  they make up half the buffer. Streaming is linear in the input however it
  is chunked.

## Consequences

Deeply nested hostile input throws normal errors, and no chunking of the
input makes the stream decoder quadratic. The scanner duplicates the
decoder's well-formedness rules, so a change to those rules must be made in
both places; the fuzz test compares the two on every mutated input. Deeply nested `Value` trees built by hand can still overflow the
stack in the synthesized `Equatable`/`Hashable` or on deallocation; the
encoder limit keeps library-built trees shallow.
