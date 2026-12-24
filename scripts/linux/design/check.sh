#!/bin/sh
# Runs on the design computer: makes a small house, saves its drawings, then lets Flisk Control press FreeCAD's menu.
set -e
cd "$(mktemp -d)"
python3 /opt/flisk/small_house.py house.ifc
. /opt/flisk/desk.sh
export FLISK_DESK=1 LIBGL_ALWAYS_SOFTWARE=1
flisk-design house.ifc out >/dev/null || { cat out/report.json out/freecad.log; exit 1; }
python3 - <<'P'
import json
r = json.load(open('out/report.json'))
want = {'view-1.png', 'view-2.png', 'view-3.png', 'view-4.png', 'plan.pdf', 'plan.png', 'exploded.png', 'project.FCStd'}
assert set(r['files']) == want, r['files']
assert r['plan'] == {'rooms': 1, 'area': 18.36, 'width_mm': 6000, 'depth_mm': 4000}, r['plan']
assert r['reopened'] == 6, r
print('PASS: plan, views, exploded view and project saved; the project opened again')
P
python3 /opt/flisk/hands.py out/project.FCStd copy.FCStd
