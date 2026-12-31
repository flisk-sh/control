#!/usr/bin/env bash
# Compiles with swiftc alone (no Xcode, no SwiftPM), so it works on any Mac with the Command Line Tools.
#   scripts/compile.sh                                  everything into build/bin for this Mac
#   OUT=build/x ARCH=x86_64 OPT=-O scripts/compile.sh   another folder, architecture or optimisation
#   ONLY=tests|mac|app|fixture scripts/compile.sh       only that part and what it needs
set -euo pipefail
cd "$(dirname "$0")/.."
out="${OUT:-build/bin}"; arch="${ARCH:-$(uname -m)}"; opt="${OPT:--Onone}"; only="${ONLY:-all}"
mkdir -p "$out"
flags=(-swift-version 5 "$opt" -target "$arch-apple-macos14.0" -I "$out" -L "$out")
# --say, --request and --target-pid drive the app from outside, for the tests. bundle.sh leaves them out of the app people run.
[[ "${TESTING:-1}" = 1 ]] && flags+=(-D TESTING)
want() { [ "$only" = all ] || [ "$only" = "$1" ]; }
# The speech library, for the app only (docs/adr/0020). Without Rust the app hears through Flisk.
voice=()
if want mac || want app; then
  bash scripts/tinyasr.sh "$arch"
  if [ -f "build/tinyasr/$arch/libtinyasr.a" ]; then
    flags+=(-I build/tinyasr/include); voice=(-L "build/tinyasr/$arch" -ltinyasr)
  fi
fi
lib() {
  swiftc "${flags[@]}" -parse-as-library -emit-library -static -emit-module -module-name "$1" \
    -emit-module-path "$out/$1.swiftmodule" -o "$out/lib$1.a" "${@:2}"
}
lib TalkCore Sources/TalkCore/*.swift
if want tests; then swiftc "${flags[@]}" -module-name CoreTests Tests/Core/*.swift -lTalkCore -o "$out/core-tests"; fi
if want mac || want app; then lib TalkMac Sources/TalkMac/*.swift; fi
if want app; then swiftc "${flags[@]}" -module-name FliskControl Sources/FliskControl/*.swift -lTalkMac -lTalkCore ${voice[@]+"${voice[@]}"} -o "$out/FliskControl"; fi
if want fixture; then swiftc "${flags[@]}" -module-name TalkFixture Sources/TalkFixture/*.swift -o "$out/TalkFixture"; fi
