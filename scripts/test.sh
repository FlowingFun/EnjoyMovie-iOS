#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -parse EnjoyMovie/*.swift
swiftc -O EnjoyMovie/Library.swift EnjoyMovie/Routes.swift scripts/Tests.swift -o build/tests
build/tests
