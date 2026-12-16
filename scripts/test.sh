#!/usr/bin/env bash
# swift test, also with the Command Line Tools only: they keep Testing.framework outside the default search path.
set -euo pipefail
cd "$(dirname "$0")/.."
fw=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
lib=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
if [ -d "$fw/Testing.framework" ] && ! xcrun --show-sdk-platform-path >/dev/null 2>&1; then
  exec swift test -Xswiftc -F -Xswiftc "$fw" -Xlinker -F -Xlinker "$fw" -Xlinker -rpath -Xlinker "$fw" -Xlinker -rpath -Xlinker "$lib" "$@"
fi
exec swift test "$@"
