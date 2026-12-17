#!/usr/bin/env bash
# Speaks a request and checks what Flisk Control would do with it, on a fake Mac. Needs the internet.
#   scripts/voice-test.sh [--times 5] [--voice Daniel] [--flisk]
set -euo pipefail
cd "$(dirname "$0")/.."
out="${OUT:-build/voice}"
OUT="$out" ONLY=tests bash scripts/compile.sh
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -I "$out" -L "$out" -module-name VoiceTest Tests/Voice/main.swift -lTalkCore -o "$out/voice-test"
exec "$out/voice-test" "$@"
