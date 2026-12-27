#!/bin/sh
# Installs Flisk Control on a Mac: downloads the latest release, puts it in Applications and opens it.
# The app is not notarized by Apple, so macOS blocks a copy downloaded in a browser. A file curl saves has no
# quarantine flag, so this installs the same release zip with nothing to click through.
# It deletes nothing: an older copy goes to the Trash.
# Source: https://github.com/flisk-sh/control (website/public/install.sh)
set -eu

[ "$(uname -s)" = "Darwin" ] || { echo "Flisk Control needs macOS." >&2; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || { echo "Flisk Control needs macOS 14 or later." >&2; exit 1; }

dir=/Applications
[ -w "$dir" ] || { dir="$HOME/Applications"; mkdir -p "$dir"; }
app="$dir/Flisk Control.app"
tmp="$(mktemp -d)"

echo "Downloading Flisk Control..."
curl --proto =https -fsSL "https://github.com/flisk-sh/control/releases/latest/download/Flisk-Control-macOS.zip" -o "$tmp/app.zip" || {
  echo "There is no ready-made download yet. Build it from the source instead: https://github.com/flisk-sh/control#build-it" >&2
  exit 1
}
ditto -x -k "$tmp/app.zip" "$tmp/new"
[ -x "$tmp/new/Flisk Control.app/Contents/MacOS/FliskControl" ] || { echo "The download did not contain Flisk Control.app." >&2; exit 1; }

# A running copy has to close before it can be replaced.
if pgrep -x FliskControl >/dev/null 2>&1; then
  osascript -e 'tell application id "si.flisk.control" to quit' >/dev/null 2>&1 || true
  sleep 1
fi
old=""
if [ -e "$app" ]; then
  old="$(codesign -d -r- "$app" 2>/dev/null || echo unknown)"
  mv "$app" "$HOME/.Trash/Flisk Control $(date +%Y-%m-%d-%H%M%S).app"
  echo "Moved the older copy to the Trash."
fi
ditto "$tmp/new/Flisk Control.app" "$app"

# macOS ties the Accessibility permission to the signature. For a differently signed copy the old entry still looks
# switched on but does not count, so it is removed and you turn it on once more.
if [ -n "$old" ] && [ "$old" != "$(codesign -d -r- "$app" 2>/dev/null || echo unknown)" ]; then
  if tccutil reset Accessibility si.flisk.control >/dev/null 2>&1; then
    echo "Cleared the old Accessibility permission. Turn on Flisk Control when macOS asks."
  else
    echo "If Flisk Control shows no tick for Accessibility, press Fix it in its Settings."
  fi
fi

echo "Installed $app"
[ -n "${FLISK_CONTROL_NO_OPEN:-}" ] || open "$app"
