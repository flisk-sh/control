// The app that people run: opens a session from the menu, connects with remote.mjs over the live relay, presses Allow, types and stops.
//   node scripts/app-test.mjs     macOS, after scripts/bundle.sh, with Accessibility allowed for the terminal. Pictures go to build/app-test.
import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
const root = new URL('..', import.meta.url).pathname, out = join(root, 'build/app-test');
mkdirSync(out, { recursive: true });
const sleep = (ms) => new Promise((f) => setTimeout(f, ms));
const osa = (s) => { console.log('   ' + s.split('\n').slice(0, 2).join(' ').slice(0, 120)); return execFileSync('/usr/bin/osascript', ['-e', s], { encoding: 'utf8', timeout: 30000 }).trim(); };
const shot = (n) => { try { execFileSync('/usr/sbin/screencapture', ['-x', '-t', 'jpg', join(out, n + '.jpg')], { timeout: 10000 }); } catch (e) { console.log(`no picture ${n}: ${e.message}`); } };
process.on('uncaughtException', (e) => { console.log('FAIL ' + e.message); shot('failed'); process.exit(1); });
const inApp = (s) => osa(`tell application "System Events" to tell process "FliskControl"\n${s}\nend tell`);
const run = (...a) => new Promise((done) => { const p = spawn(process.execPath, [join(root, 'website/public/remote.mjs'), ...a]); let t = ''; p.stdout.on('data', (d) => (t += d)); p.stderr.on('data', (d) => (t += d)); p.on('close', (code) => done({ code, t })); });
const must = (ok, what, more = '') => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${what}`); if (!ok) { shot('failed'); console.log(more); process.exit(1); } };
const all = () => inApp('set t to ""\nrepeat with w in windows\nrepeat with e in (entire contents of w)\ntry\nset t to t & (role of e) & "|" & (name of e as text) & "|" & (value of e as text) & "\\n"\nend try\nend repeat\nend repeat\nreturn t');
const press = (name) => inApp(`repeat with w in windows\nrepeat with e in (entire contents of w)\ntry\nif role of e is "AXButton" and (name of e is "${name}" or description of e is "${name}") then\nclick e\nreturn "yes"\nend if\nend try\nend repeat\nend repeat\nreturn "no"`);

execFileSync('/usr/bin/defaults', ['write', 'si.flisk.control', 'firstRunDone', '-bool', 'true']);
// Started from here, not with `open`, so that it may use the Accessibility permission of this terminal.
const app = spawn(join(root, 'build/Flisk Control.app/Contents/MacOS/FliskControl'), { stdio: 'ignore' });
process.on('exit', () => app.kill()); await sleep(4000);
// TextEdit is opened with a file and read through the session: macOS asks a person before a script may control TextEdit itself.
writeFileSync(join(out, 'note.txt'), 'Note\n');
execFileSync('/usr/bin/open', ['-a', 'TextEdit', join(out, 'note.txt')]); await sleep(4000); shot('0-start');
inApp('click menu bar item 1 of menu bar (count of menu bars)'); await sleep(700); shot('1-menu');
inApp('click menu item "Let someone control this Mac..." of menu 1 of menu bar item 1 of menu bar (count of menu bars)'); await sleep(5000); shot('2-code');
const seen = all(), code = seen.match(/FC-[0-9A-Z-]{35}/)?.[0];
must(code, 'the code is on screen', seen); must(/Ready\./.test(seen), 'the app reached the live relay', seen);
const hello = run('connect', code, '--name', 'Claude (test)'); await sleep(4000); shot('3-allow');
must(press('Allow') === 'yes', 'Allow was pressed', all());
const h = await hello; must(h.code === 0, 'the helper is in', h.t); console.log(h.t); shot('4-bar');
const field = h.t.match(/^ *(\d+) field/m)?.[1];
const typed = await run('type', 'Hello from far away', ...(field ? ['--into', field] : []));
must(typed.code === 0 && typed.t.includes('Hello from far away'), 'typing arrives in TextEdit', typed.t); shot('5-typed');
must(press('Stop') === 'yes', 'Stop was pressed', all()); await sleep(1500);
const after = await run('type', 'too late'); must(after.code !== 0, 'nothing works after Stop', after.t); console.log(after.t); shot('6-after');
process.exit(0);
