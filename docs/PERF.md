# Performance

Benchmark: encode and decode 1,000,000 small maps (three string keys, mixed
value types), measured with the `CBORBenchmark` executable in release mode.

```
$ swift build -c release --product CBORBenchmark
$ .build/release/CBORBenchmark
maps: 1000000
encode: 0.194s  (5160651 maps/s)
decode: 0.330s  (3028091 maps/s)
```

The decode phase uses the streaming decoder (`CBORStreamDecoder`), feeding the
encoded buffer in 4 KiB chunks and pulling items one at a time.

## How to run

```
# Full run (1,000,000 maps)
swift build -c release --product CBORBenchmark
.build/release/CBORBenchmark

# Quick run (10,000 maps) — used by CI
swift build -c release --product CBORBenchmark
.build/release/CBORBenchmark --quick
```

## Notes

- Numbers are wall-clock on the machine that ran them; treat them as relative,
  not absolute.
- The encode phase encodes the map 1,000,000 times and concatenates the bytes.
- The decode phase streams the concatenated buffer item by item.
