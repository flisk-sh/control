// The app that people run: opens a session from the menu, connects with remote.mjs over the live relay, presses Allow, types and stops.
//   node scripts/app-test.mjs     macOS, after scripts/bundle.sh, with Accessibility allowed for the terminal. Pictures go to build/app-test.
import { execFileSync, spawn } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { homedir } from 'node:os';
import { basename, join } from 'node:path';
const root = new URL('..', import.meta.url).pathname, out = join(root, 'build/app-test');
mkdirSync(out, { recursive: true });
const sleep = (ms) => new Promise((f) => setTimeout(f, ms));
const osa = (s) => { console.log('   ' + s.split('\n').slice(0, 2).join(' ').slice(0, 120)); return execFileSync('/usr/bin/osascript', ['-e', s], { encoding: 'utf8', timeout: 30000 }).trim(); };
const shot = (n) => { try { execFileSync('/usr/sbin/screencapture', ['-x', '-t', 'jpg', join(out, n + '.jpg')], { timeout: 10000 }); } catch (e) { console.log(`no picture ${n}: ${e.message}`); } };
process.on('uncaughtException', (e) => { console.log('FAIL ' + e.message); shot('failed'); process.exit(1); });
const inApp = (s) => osa(`tell application "System Events" to tell process "FliskControl"\n${s}\nend tell`);
const run = (...a) => new Promise((done) => { const p = spawn(process.execPath, [join(root, 'website/public/remote.mjs'), ...a]); let t = ''; p.stdout.on('data', (d) => (t += d)); p.stderr.on('data', (d) => (t += d)); p.on('close', (code) => done({ code, t })); });
const must = (ok, what, more = '') => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${what}`); if (!ok) { shot('failed'); console.log(more); process.exit(1); } };
/// A real click with the mouse; x and y are parts of the screen's width and height.
const clickAt = async (x, y) => {
  execFileSync('/usr/bin/osascript', ['-l', 'JavaScript', '-e', `ObjC.import('CoreGraphics'); const s = $.CGDisplayBounds($.CGMainDisplayID()).size, at = { x: ${x} * s.width, y: ${y} * s.height };
    for (const t of [5, 1, 2]) { $.CGEventPost(0, $.CGEventCreateMouseEvent($(), t, at, 0)); delay(0.15); }`], { timeout: 30000 });
  await sleep(700);
};
// Scripts cannot see into these floating windows, so the test does what a person does: it finds the green button and clicks it with the mouse.
const press = async (what, left = 0.35, right = 0.65, top = 0.025, bottom = 0.6) => {
  const png = join(out, 'now.png'), bmp = join(out, 'now.bmp');
  execFileSync('/usr/sbin/screencapture', ['-x', png], { timeout: 10000 });
  execFileSync('/usr/bin/sips', ['-s', 'format', 'bmp', png, '--out', bmp], { stdio: 'ignore', timeout: 20000 });
  const b = readFileSync(bmp), start = b.readUInt32LE(10), w = b.readInt32LE(18), high = b.readInt32LE(22), h = Math.abs(high), n = b.readUInt16LE(28) / 8, row = Math.ceil((w * n) / 4) * 4;
  const green = (x, y) => { const o = start + (high > 0 ? h - 1 - y : y) * row + x * n, [bl, g, r] = [b[o], b[o + 1], b[o + 2]]; return g - r > 80 && g - bl > 20 && g > 90 && g < 180 && r < 70; };
  // From the bottom up to the first row that is green over the width of a button, so that a green spot in the Dock does not count.
  let low = -1; const xs = [], ys = [];
  for (let y = Math.floor(h * bottom); y > h * top && (low < 0 || y > low - 30); y--) {
    const at = []; for (let x = Math.floor(w * left); x < w * right; x++) if (green(x, y)) at.push(x);
    if (low < 0 && at.length < w / 60) continue;
    if (low < 0) low = y;
    for (const x of at) { xs.push(x); ys.push(y); }
  }
  must(xs.length > 200, `the green button for "${what}" is on screen`, `${xs.length} green points in ${w}x${h}`);
  const mid = (a) => (a.reduce((m, v) => Math.min(m, v), Infinity) + a.reduce((m, v) => Math.max(m, v), 0)) / 2;
  await clickAt(mid(xs) / w, mid(ys) / h);
};

execFileSync('/usr/bin/defaults', ['write', 'si.flisk.control', 'firstRunDone', '-bool', 'true']);
// Started from here, not with `open`, so that it may use the Accessibility permission of this terminal.
const app = spawn(join(root, 'build/Flisk Control.app/Contents/MacOS/FliskControl'), { stdio: 'ignore' });
process.on('exit', () => app.kill()); await sleep(4000);
// TextEdit is opened with a file and read through the session: macOS asks a person before a script may control TextEdit itself.
writeFileSync(join(out, 'note.txt'), 'Note\n');
execFileSync('/usr/bin/open', ['-a', 'TextEdit', join(out, 'note.txt')]); await sleep(4000); shot('0-start');
const menu = (item) => { inApp('click menu bar item 1 of menu bar (count of menu bars)'); execFileSync('/bin/sleep', ['0.7']); inApp(`click menu item "${item}" of menu 1 of menu bar item 1 of menu bar (count of menu bars)`); };
/// Runs a step of the helper. When the Mac asks the person first, the green button is pressed. Says if it asked.
const step = async (...a) => {
  const going = run(...a), asked = (await Promise.race([going, sleep(6000)])) === undefined;
  if (asked) { shot('asked-' + a[0]); await press(`yes to ${a[0]}`, 0.56, 0.62, 0.8, 0.94); }
  const r = await Promise.race([going, sleep(20000)]);
  return { ...(r ?? { code: 1, t: 'no answer in 20 seconds' }), asked };
};
const connect = async (pictures) => {
  menu('Let someone control this Mac...'); await sleep(5000); shot('2-code');
  await press('Copy code');
  const code = execFileSync('/usr/bin/pbpaste', { encoding: 'utf8' }).match(/FC-[0-9A-Z-]{35}/)?.[0];
  must(code, 'the window gives a code');
  const hello = run('connect', code, '--name', 'Claude (test)'); await sleep(4000);
  if (pictures) await clickAt(766 / 1920, 190 / 1080);   // the box before "Also send pictures"
  shot('3-allow' + (pictures ? '-pictures' : '')); await press('Allow');
  const h = await Promise.race([hello, sleep(20000).then(() => ({ code: 1, t: 'no answer in 20 seconds' }))]);
  must(h.code === 0, 'the helper is in', h.t); return h;
};

// What the AI gets: the text is on this Mac, in a window of its own.
const shown = async (name) => {
  menu('Show what the AI gets'); await sleep(3000); shot(name);
  await press('Copy', 0.6, 0.8);
  const text = execFileSync('/usr/bin/pbpaste', { encoding: 'utf8' });
  await clickAt(456 / 900, 18 / 506);                      // its close button
  return text;
};
const told = await shown('1-what-the-ai-gets');
must(told.startsWith('App: TextEdit\nWindow: note.txt') && told.includes('= "Note"'), 'the person sees what the AI would get', told);
execFileSync('/usr/bin/open', ['-a', 'TextEdit']); await sleep(1000);

const h = await connect(false); console.log(h.t); shot('4-bar');
const field = h.t.match(/^ *(\d+) field/m)?.[1];
const typed = await run('type', 'Hello from far away', ...(field ? ['--into', field] : []));
must(typed.code === 0 && typed.t.includes('Hello from far away'), 'typing arrives in TextEdit', typed.t); shot('5-typed');
const no = await run('picture', join(out, 'no.jpg')); must(no.code !== 0 && /did not allow pictures/.test(no.t), 'no picture without permission', no.t);

const file = join(out, `sent-${Date.now()}.txt`); writeFileSync(file, 'A file from far away\n');
const put = await step('put', file);
must(put.asked, 'a file is asked about first', put.t);
must(put.code === 0 && readFileSync(join(homedir(), 'Downloads', basename(file)), 'utf8') === 'A file from far away\n', 'the file is in Downloads', put.t);

let pressed = 0;
const web = createServer((q, s) => { if (q.url === '/hit') pressed++; s.writeHead(200, { 'content-type': 'text/html' }).end('<title>Far page</title><h1>Far page</h1><button onclick="fetch(\'/hit\');this.textContent=\'Thanks\'">Say hello</button><p style="height:4000px">long</p><p>The end</p>'); }).listen(18932);
await step('url', 'http://localhost:18932/a'); await sleep(5000);
let page = await run('look'); if (!/Say hello/.test(page.t)) { await sleep(4000); page = await run('look'); }
shot('6-page');
const button = page.t.match(/^ *(\d+) button "Say hello"/m)?.[1]; must(button, 'the address opens and its page is read', page.t);
const clicked = await step('click', button); await sleep(500);
must(pressed === 1, 'a click from far away lands once', `${pressed} ${clicked.t}`);
must((await step('scroll', 'down')).code === 0, 'scrolling works'); must((await step('press', 'escape')).code === 0, 'a key works');
web.close();

// Two Finder tabs: the one behind says what else is open, so its name must not leave the Mac.
const secret = join(out, 'Zebra taxes'); mkdirSync(secret, { recursive: true });
execFileSync('/usr/bin/open', ['-a', 'Finder', secret]); await sleep(3000);
const newTab = await step('press', 'cmd+t'); await sleep(2000); shot('7-finder-tabs');
const finder = await run('look');
must(/^Finder \|/m.test(finder.t) && !finder.t.includes('Zebra'), 'the name of another Finder tab stays on the Mac', newTab.t + finder.t);
const own = await shown('8-finder-text');
must(own.startsWith('App: Finder') && !own.includes('Zebra') && own.includes('private'), 'and the person can see that', own);
execFileSync('/usr/bin/open', ['-a', 'Finder']); await sleep(1000);

await press('Stop'); await sleep(1500);
const after = await run('type', 'too late'); must(after.code !== 0, 'nothing works after Stop', after.t); console.log(after.t); shot('9-after');

execFileSync('/usr/bin/open', ['-a', 'TextEdit']); await sleep(1500);
await connect(true);
const jpg = join(out, 'far.jpg'), picture = await run('picture', jpg);
must(picture.code === 0 && existsSync(jpg) && readFileSync(jpg).length > 5000, 'a picture arrives when it is allowed', picture.t);
must((await run('stop')).code === 0, 'the helper can end the session');
console.log('app test passed');
process.exit(0);
