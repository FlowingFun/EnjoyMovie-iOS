#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O EnjoyMovie/Library.swift scripts/Benchmark.swift -o build/benchmark
build/benchmark
swiftc -O EnjoyMovie/Library.swift scripts/InteractionBenchmark.swift -o build/interactions
build/interactions
