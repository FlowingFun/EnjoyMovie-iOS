#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
out=$(mktemp -d "$PWD/build/archive.XXXXXX")
trap 'rm -rf "$out"' EXIT
xcodebuild -project EnjoyMovie.xcodeproj -scheme EnjoyMovie -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$out/App.xcarchive" \
  MARKETING_VERSION="${1:-1.4.16}" CURRENT_PROJECT_VERSION="${2:-1}" \
  ENJOYMOVIE_API_BASE_URL="${ENJOYMOVIE_API_BASE_URL:-}" CODE_SIGNING_ALLOWED=NO archive
mkdir "$out/Payload"
cp -R "$out/App.xcarchive/Products/Applications/EnjoyMovie.app" "$out/Payload/"
(cd "$out" && zip -qry EnjoyMovie.ipa Payload)
mv "$out/EnjoyMovie.ipa" build/
unzip -tq build/EnjoyMovie.ipa
shasum -a 256 build/EnjoyMovie.ipa
