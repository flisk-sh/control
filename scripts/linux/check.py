"""Drives a real program on a screen with no monitor, through flisk-control-linux only, and checks the result."""
import json
import os
import subprocess
import sys
import tempfile


def fc(*args, ok=True):
    r = subprocess.run(['flisk-control-linux', *args], capture_output=True, text=True)
    out = json.loads(r.stdout or '{}')
    if ok and not out.get('ok'):
        sys.exit(f"FAIL {args}: {r.stdout} {r.stderr}")
    return out, r.returncode


fc('open', 'galculator')
controls = fc('screen')[0]['controls']
by = {c['name']: c['id'] for c in controls if c['role'] in ('toggle button', 'push button')}
print(f"screen: {len(controls)} named controls")
# 18 x 8.4, pressed button by button, by name.
for name in ['1', '8', '*', '8', '.', '4', '=']:
    fc('click', str(by[name]))
display = [c for c in fc('screen')[0]['controls'] if c['role'] == 'text']
value = fc('text', str(display[0]['id']))[0]['text'].strip()
print('display says:', value)
# A folder only this user can read, not a shared one.
shot = fc('shot', os.path.join(tempfile.mkdtemp(), 'screen.png'))[0]
print('picture:', shot['bytes'], 'bytes')
# A control that is not there is an error, not a silent success.
out, code = fc('click', '999999', ok=False)
missing = not out.get('ok') and code == 1
ok = value in ('151.2', '151,2') and shot['bytes'] > 5000 and missing
print('PASS' if ok else 'FAIL')
sys.exit(0 if ok else 1)
