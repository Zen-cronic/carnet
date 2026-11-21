#!/bin/sh
# Builds and runs the dictation measurement on this Mac (eval/prereg/speaking-2026-11-21.md, amendment 1).
# Usage: sh eval/speaking/host/run.sh <output folder> [build folder]
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../.." && pwd)"
out="$1"
build="${2:-$(mktemp -d)}"
mkdir -p "$out" "$build"
swiftc -O -D SPEAKING_HOST -swift-version 6 -target arm64-apple-macos26.0 \
  "$repo/ios/Carnet/Speaking/SpeechEngine.swift" "$repo/ios/Carnet/Eval/ClipFeeder.swift" "$here/main.swift" \
  -o "$build/speaking-host"
"$build/speaking-host" "$repo/eval/speaking" "$out"
