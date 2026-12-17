#!/bin/bash
# Draws the pictures in public/media/app from the app's own panel code, so they never differ from the app.
# Opens no window. Needs Apple's Command Line Tools and cwebp (brew install webp).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; app="$here/../../../Sources/FliskControl"; to="$here/../../public/media/app"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/out" "$to"
cp "$app/Theme.swift" "$here/main.swift" "$tmp/"
# The same views. Only the lines that would put a panel on the screen are switched off.
sed -e 's/if !panel.isVisible { panel.orderFrontRegardless() }//' -e 's/NSAccessibility.post(element: NSApp as Any.*/_ = (text,/' \
    -e 's/^ *userInfo: \[.announcement: text.*/0)/' "$app/Hud.swift" > "$tmp/Hud.swift"
sed -e 's/panel.orderFrontRegardless()//' -e 's/private struct CompanionView/struct CompanionView/' -e 's/fileprivate var mood/var mood/' "$app/Companion.swift" > "$tmp/Companion.swift"
swiftc -O -swift-version 5 "$tmp"/{Theme,Hud,Companion,main}.swift -o "$tmp/shots"
"$tmp/shots" "$tmp/out"
for f in "$tmp"/out/*.png; do cwebp -quiet -q 89 "$f" -o "$to/$(basename "$f" .png).webp"; done
