#!/bin/sh
# Runs exactly what CI runs: build the package and run the tests.
set -eu
cd "$(dirname "$0")/.."
swift build
swift test
