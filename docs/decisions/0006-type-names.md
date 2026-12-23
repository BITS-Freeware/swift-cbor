# 0006: Every Public Type Starts With CBOR

## Context

0.1 has public types named `Value`, `Diagnostic`, and `Tags` next to types such as `CBOREncoder`. An app often has a `Value` of its own, and so do other libraries, and then each use needs the module's name in front.

## Decision

The types are `CBORValue`, `CBORDiagnostic`, and `CBORTags`. The old names stay as deprecated aliases until 1.0.

## Consequences

Code for 0.1 compiles with a warning that names the replacement.
