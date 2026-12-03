# 0003 — Streaming decode reuses the bulk decoder's item path

## Context

M7 requires decoding from a `FileHandle` or an `AsyncSequence` of bytes, item
by item, without loading the whole input. The bulk decoder
(`CBORValueDecoder.decode`) already parses one item from a byte buffer via a
private `decodeItem(_:_:depth:)` that advances a position cursor and throws
`CBORDecodingError` on a syntax problem.

Two design questions came up:

1. Should the streaming decoder re-implement parsing, or reuse `decodeItem`?
2. In streaming mode, a declared length that runs past the *current* buffer
   is normal (more bytes are on the way), but the bulk decoder reports that
   as a hard `lengthPastEnd` error. How does the stream distinguish "need more
   bytes" from "genuinely malformed"?

## Decision

- Reuse `decodeItem` (made `public`) so streaming and bulk decodes share one
  code path and enforce the same `limits`. The stream keeps a small buffer of
  the current (partial) item plus freshly fed bytes, and drops consumed bytes
  after each successful item.
- In the streaming wrapper, both `truncated` and `lengthPastEnd` are treated
  as "incomplete, feed more bytes" (return `nil`), not errors. A genuinely
  absurd length is caught by `finish()`, which throws `truncated` if a
  partial item is still buffered when the source is exhausted.

## Consequences

- One parser, two front-ends: a bug fixed in the bulk path is fixed in the
  stream path for free.
- The stream cannot distinguish a real `lengthPastEnd` from a not-yet-complete
  item mid-stream, so it defers that judgment to `finish()`. This is safe
  because a well-formed stream always ends with a complete item.
- The `CBORStreamDecoder` API is `feed(_:)` + `next()` + `finish()`, plus
  convenience `decodeItems(fromFile:)` and `items(from:)` (AsyncSequence).
