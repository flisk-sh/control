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
# A house from a plain description, all the way to the drawings, and ones that cannot be built.
sh /opt/flisk/pod.sh /opt/flisk/house.example.json described
python3 - <<'P'
import json, os, subprocess
r, h, d = (json.load(open(f'described/{n}.json')) for n in ('report', 'house-report', 'done'))
assert d == {'ok': True, 'step': 'drawings'}, d
assert h['area'] == 36.82 and h['differs'] == [], h
assert r['plan'] == {'rooms': 2, 'area': 36.82, 'width_mm': 8000, 'depth_mm': 6000}, r['plan']
example = json.load(open('/opt/flisk/house.example.json'))


def house(change, name):
    x = json.loads(json.dumps(example))
    change(x)
    json.dump(x, open('x.json', 'w'))
    out = subprocess.run(['python3', '/opt/flisk/house.py', 'x.json', name], capture_output=True, text=True)
    return out.returncode, json.loads(out.stdout)


wrong = {
    'goes out of wall': lambda x: x['openings'][0].update(at=7.5),
    'overlap': lambda x: x['openings'][1].update(at=1.2),
    'there is no wall': lambda x: x['openings'][0].update(wall='nowhere'),
    'the box has no size': lambda x: x['walls'][0].update(box=[8, 0, 0, 0.4]),
    'is there twice': lambda x: x['walls'][1].update(id='S'),
    'a number from': lambda x: x['roof'].update(pitch='steep'),
    'write it as #rrggbb': lambda x: x['walls'][0].update(colour='red; echo hi'),
    'there is no roof': lambda x: x.pop('roof'),
}
for says, spoil in wrong.items():
    code, out = house(spoil, 'wrong.ifc')
    assert code == 1 and says in out['error'], (says, out)
    assert not os.path.exists('wrong.ifc'), says
code, out = house(lambda x: x['rooms'][0].update(area=25), 'differs.ifc')
assert code == 0 and out['differs'] == ['room 1: 18.72 m2 in the model, 25.00 m2 in the task'], out
print('PASS: a house from its description, 8 wrong ones refused with a reason, a room that differs is named')
P
# Last, because a program sometimes shows no names (README).
cd out && python3 /opt/flisk/hands.py
