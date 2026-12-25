// The app that people run: opens a session from the menu, connects with remote.mjs over the live relay, presses Allow, types and stops.
//   node scripts/app-test.mjs     macOS, after scripts/bundle.sh, with Accessibility allowed for the terminal. Pictures go to build/app-test.
import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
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
// Scripts cannot see into these floating windows, so the test does what a person does: it finds the green button and clicks it with the mouse.
const press = async (what) => {
  const png = join(out, 'now.png'), bmp = join(out, 'now.bmp');
  execFileSync('/usr/sbin/screencapture', ['-x', png], { timeout: 10000 });
  execFileSync('/usr/bin/sips', ['-s', 'format', 'bmp', png, '--out', bmp], { stdio: 'ignore', timeout: 20000 });
  const b = readFileSync(bmp), start = b.readUInt32LE(10), w = b.readInt32LE(18), high = b.readInt32LE(22), h = Math.abs(high), n = b.readUInt16LE(28) / 8, row = Math.ceil((w * n) / 4) * 4;
  const green = (x, y) => { const o = start + (high > 0 ? h - 1 - y : y) * row + x * n, [bl, g, r] = [b[o], b[o + 1], b[o + 2]]; return g - r > 80 && g - bl > 20 && g > 90 && g < 180 && r < 70; };
  let low = -1; const xs = [], ys = [];
  for (let y = Math.floor(h * 0.6); y > h * 0.025 && (low < 0 || y > low - 30); y--) for (let x = Math.floor(w * 0.35); x < w * 0.65; x++) if (green(x, y)) { if (low < 0) low = y; xs.push(x); ys.push(y); }
  must(xs.length > 200, `the green button for "${what}" is on screen`, `${xs.length} green points in ${w}x${h}`);
  const mid = (a) => (a.reduce((m, v) => Math.min(m, v), Infinity) + a.reduce((m, v) => Math.max(m, v), 0)) / 2;
  execFileSync('/usr/bin/osascript', ['-l', 'JavaScript', '-e', `ObjC.import('CoreGraphics'); const k = $.CGDisplayBounds($.CGMainDisplayID()).size.width / ${w}, at = { x: ${mid(xs)} * k, y: ${mid(ys)} * k };
    for (const t of [5, 1, 2]) { $.CGEventPost(0, $.CGEventCreateMouseEvent($(), t, at, 0)); delay(0.15); }`], { timeout: 30000 });
  await sleep(700);
};

execFileSync('/usr/bin/defaults', ['write', 'si.flisk.control', 'firstRunDone', '-bool', 'true']);
// Started from here, not with `open`, so that it may use the Accessibility permission of this terminal.
const app = spawn(join(root, 'build/Flisk Control.app/Contents/MacOS/FliskControl'), { stdio: 'ignore' });
process.on('exit', () => app.kill()); await sleep(4000);
// TextEdit is opened with a file and read through the session: macOS asks a person before a script may control TextEdit itself.
writeFileSync(join(out, 'note.txt'), 'Note\n');
execFileSync('/usr/bin/open', ['-a', 'TextEdit', join(out, 'note.txt')]); await sleep(4000); shot('0-start');
inApp('click menu bar item 1 of menu bar (count of menu bars)'); await sleep(700); shot('1-menu');
inApp('click menu item "Let someone control this Mac..." of menu 1 of menu bar item 1 of menu bar (count of menu bars)'); await sleep(5000); shot('2-code');
await press('Copy code');
const code = execFileSync('/usr/bin/pbpaste', { encoding: 'utf8' }).match(/FC-[0-9A-Z-]{35}/)?.[0];
must(code, 'the window gives a code');
const hello = run('connect', code, '--name', 'Claude (test)'); await sleep(4000); shot('3-allow');
await press('Allow');
const h = await Promise.race([hello, sleep(20000).then(() => ({ code: 1, t: 'no answer in 20 seconds' }))]); must(h.code === 0, 'the helper is in', h.t); console.log(h.t); shot('4-bar');
const field = h.t.match(/^ *(\d+) field/m)?.[1];
const typed = await run('type', 'Hello from far away', ...(field ? ['--into', field] : []));
must(typed.code === 0 && typed.t.includes('Hello from far away'), 'typing arrives in TextEdit', typed.t); shot('5-typed');
await press('Stop'); await sleep(1500);
const after = await run('type', 'too late'); must(after.code !== 0, 'nothing works after Stop', after.t); console.log(after.t); shot('6-after');
process.exit(0);
