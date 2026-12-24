"""Presses FreeCAD's own menu by the names of its items, through flisk-control-linux only: saves a copy of a project.

  hands.py project.FCStd copy.FCStd
"""
import json
import os
import subprocess
import sys
import time


def fc(*args):
    r = subprocess.run(['flisk-control-linux', *args], capture_output=True, text=True)
    out = json.loads(r.stdout or '{}')
    if not out.get('ok'):
        sys.exit(f'FAIL {args}: {r.stdout} {r.stderr}')
    return out


def press(roles, *names, seconds=30, window=''):
    """Waits until a control with one of these names is there, then presses it."""
    end = time.time() + seconds
    while time.time() < end:
        for c in fc('screen')['controls']:
            if c['role'] in roles and c['name'].replace('&', '').rstrip('.…') in names and c['enabled'] and window in c['window']:
                fc('click', str(c['id']))
                time.sleep(1)
                return c['name']
        time.sleep(1)
    fc('shot', os.path.join(os.path.dirname(target), 'stuck.png'))
    sys.exit(f'FAIL: {names} never came on the screen; ' + str([c['name'] for c in fc('screen')['controls'] if c['role'] in roles][:60]))


source, target = (os.path.realpath(a) for a in sys.argv[1:3])
if os.path.exists(target):
    os.remove(target)
# Read too early, while it starts, FreeCAD never shows its names.
os.environ['FLISK_CONTROL_OPEN_WAIT'] = '15'
fc('open', 'freecad', source)
press(('menu item', 'menu'), 'File', seconds=60)
press(('menu item',), 'Save a Copy')
fc('key', 'ctrl+a')
fc('type', target)
# The toolbar has a "Save" too: this is the one in the dialog.
press(('push button', 'button'), 'Save', window='Save FreeCAD Document')
for _ in range(20):
    if os.path.exists(target) and os.path.getsize(target) > 1000:
        print('PASS: FreeCAD saved a copy,', os.path.getsize(target), 'bytes, pressed by name')
        sys.exit(0)
    time.sleep(1)
fc('shot', os.path.join(os.path.dirname(target), 'stuck.png'))
sys.exit('FAIL: no copy on the disk')
