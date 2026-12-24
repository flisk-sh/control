#!/bin/sh
# Draws a house on a fresh Debian 13 computer of a cloud provider, with nothing installed before:
#   pod.sh house.json out/        installs what is missing (about a minute), makes the model and the drawings
# out/ gets everything of flisk-design, model.ifc, house-report.json and, last, done.json with {"ok": ...}. It never waits for a person.
here=$(cd "$(dirname "$0")" && pwd); house=$1; out=$2
[ -f "$house" ] && [ -n "$out" ] || { sed -n '2,4p' "$0"; exit 1; }
mkdir -p "$out"; rm -f "$out/done.json"
finish() { printf '{"ok": %s, "step": "%s"}\n' "$1" "$2" > "$out/done.json"; [ "$1" = true ]; exit; }
root=''; [ "$(id -u)" = 0 ] || root='sudo -n'
if ! command -v freecad >/dev/null; then
  # The list is the one of the Dockerfile, so the two cannot drift apart.
  packages=$(sed -n '/apt-get install/,/dev\/null/p' "$here/Dockerfile" | tr -d '\\' | sed -e 's/.*--no-install-recommends//' -e 's/>.*//' | tr '\n' ' ')
  { $root apt-get update -qq && $root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $packages; } >"$out/install.log" 2>&1 || finish false install
fi
# The system's own Python: FreeCAD uses that one, and a cloud computer often has another one first in its PATH.
/usr/bin/python3 -c 'import ifcopenshell' 2>/dev/null || $root /usr/bin/python3 -m pip install -q --break-system-packages --no-cache-dir --only-binary :all: "$(grep -o 'ifcopenshell==[0-9a-z.]*' "$here/Dockerfile")" >>"$out/install.log" 2>&1 || finish false install
export PATH="$here:$here/..:/usr/bin:$PATH"
/usr/bin/python3 "$here/house.py" "$out/model.ifc" <"$house" >"$out/house-report.json" || finish false model
cp "$here/../desk.sh" "$here/" 2>/dev/null
flisk-design "$out/model.ifc" "$out" >/dev/null || finish false drawings
finish true drawings
