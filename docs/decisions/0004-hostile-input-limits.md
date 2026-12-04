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
- The stream decoder bounds the buffered bytes of an incomplete item by
  `maxInputBytes` and skips re-parsing when no new bytes arrived. It keeps the
  restart-from-zero strategy; reparse cost per item is therefore bounded by
  `maxInputBytes` rather than eliminated.

## Consequences

Deeply nested hostile input throws normal errors. A resumable stream parser
would remove the remaining quadratic cost but is a redesign, left for the
maintainer. Deeply nested `Value` trees built by hand can still overflow the
stack in the synthesized `Equatable`/`Hashable` or on deallocation; the
encoder limit keeps library-built trees shallow.
