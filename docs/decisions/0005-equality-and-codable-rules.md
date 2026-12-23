# 0005 — Equality and Codable Follow the Standards, Not 0.1.0

## Context

A review against RFC 8949 found places where 0.1.0 wrote or read something else
than the RFC says: decimal fractions and bigfloats had their two elements
swapped, tag 0 dates were refused unless they had the exact form this library
writes, and `Value` compared text by what it looks like and maps by order.

## Decision

- The RFC wins, also where 0.1.0 wrote data that then reads differently. A
  swapped decimal fraction cannot be told from a right one, so there is no
  compatible reading; the changelog says how to migrate.
- `Value` equality is the key equivalence of RFC 8949 section 5.6.1. Maps in
  another order are compared through a canonical form, so that the work does not
  double with each level of nesting.
- Equal keys in a map are kept by default, since the value model can hold them,
  and refused with `Limits.rejectsDuplicateKeys`.
- `CBORDecoder` expects exactly one item. Bytes after it are an error, because
  ignoring them hides truncated or joined messages.
- Dates are written with 3, 6, or 9 fractional digits, whichever is the least
  that gives the same `Date` back. Readers of 0.1.0 only know 3.

## Consequences

- Programs that compared maps by order, or passed sequences to `CBORDecoder`, see
  a change; the changelog lists both.
