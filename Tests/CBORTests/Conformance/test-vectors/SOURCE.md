# Test vectors

`appendix_a.json` is vendored from the [cbor/test-vectors](https://github.com/cbor/test-vectors)
repository, file `appendix_a.json`, at commit
`aba89b653e484bc8573c22f3ff35641d79dfd8c1`.

The file is a JSON array of the examples in Appendix A of RFC 8949 (CBOR),
each with a `hex` encoding, a `roundtrip` flag, a `decoded` value where the
item is representable in JSON, and a `diagnostic` form. The data is drawn
from an IETF RFC, which is freely reproducible; the repository itself ships
no license file.

To update, re-download `appendix_a.json` from the upstream repository at a
new commit and record that commit here.
