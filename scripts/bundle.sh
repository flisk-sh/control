#!/usr/bin/env bash
# Builds "build/Flisk Control.app" with swiftc alone.
#   scripts/bundle.sh            dev build for this Mac's architecture
#   scripts/bundle.sh --release  arm64 + x86_64 joined with lipo, -O, zipped to build/Flisk-Control-macOS.zip
# Signed ad hoc unless FLISK_CONTROL_SIGN_IDENTITY is set to a "Developer ID Application: ..." identity.
set -euo pipefail
cd "$(dirname "$0")/.."
release=false; [ "${1:-}" = "--release" ] && release=true
version="${FLISK_CONTROL_VERSION:-0.1.0}"; version="${version#v}"   # the release tag is v0.1.0, macOS wants 0.1.0
app="build/Flisk Control.app"; tmp="build/bundle-tmp"
command -v rsvg-convert >/dev/null || { echo "rsvg-convert is needed for the icon (brew install librsvg)." >&2; exit 1; }
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/AppIcon.iconset"

# Everything is overwritten in place, so a rebuild never needs a clean-up step.
bin="$app/Contents/MacOS/FliskControl"
if $release; then
  for arch in arm64 x86_64; do
    OUT="build/bundle-$arch" ARCH="$arch" OPT=-O ONLY=app TESTING=0 bash scripts/compile.sh
  done
  lipo -create build/bundle-arm64/FliskControl build/bundle-x86_64/FliskControl -output "$bin"
else
  arch="$(uname -m)"
  OUT="build/bundle-$arch" ONLY=app TESTING=0 bash scripts/compile.sh
  cp "build/bundle-$arch/FliskControl" "$bin"
fi

# Icon: SVG to a 1024 px PNG, then every size an .icns needs.
rsvg-convert -w 1024 -h 1024 resources/control.svg -o "$tmp/icon-1024.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$tmp/icon-1024.png" --out "$tmp/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); sips -z $d $d "$tmp/icon-1024.png" --out "$tmp/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Flisk Control</string>
  <key>CFBundleDisplayName</key><string>Flisk Control</string>
  <key>CFBundleIdentifier</key><string>si.flisk.control</string>
  <key>CFBundleExecutable</key><string>FliskControl</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSMicrophoneUsageDescription</key><string>Flisk Control listens after you press the talk keys until you pause, and again for your yes or no when it asks. What you say is sent to Flisk to become words, and the sound is not kept.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST

# Ad hoc by default, which macOS blocks after a browser download until the person allows it once (see README).
identity="${FLISK_CONTROL_SIGN_IDENTITY:--}"
if [ "$identity" = "-" ]; then
  codesign --force --deep -s - "$app"
else
  codesign --force --options runtime --timestamp --entitlements resources/entitlements.plist -s "$identity" "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
fi

if $release; then
  ditto -c -k --keepParent "$app" build/Flisk-Control-macOS.zip
  echo "Zipped: build/Flisk-Control-macOS.zip"
fi
echo "Built: $app"
