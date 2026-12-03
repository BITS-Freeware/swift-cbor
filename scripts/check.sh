#!/bin/sh
# Runs exactly what CI runs: build the package, run the tests, and run the
# quick benchmark.
set -eu
cd "$(dirname "$0")/.."
swift build
swift test
# Quick benchmark (10,000 maps) so CI exercises the benchmark path without
# paying the cost of the full 1,000,000-map run.
swift build -c release --product CBORBenchmark
.build/release/CBORBenchmark --quick
