// Tests the relay (website/worker.js) and the command (website/public/remote.mjs) together, on this computer.
//   node scripts/remote-test.mjs                 with a stand-in for the Mac
//   node scripts/remote-test.mjs PATH/FliskControl   with the real Mac program (macOS; scripts/compile.sh builds it)
import { spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import assert from 'node:assert/strict';
import * as r from '../website/public/remote.mjs';

const root = new URL('..', import.meta.url).pathname, port = 8799, relay = `http://127.0.0.1:${port}`;
const home = mkdtempSync(join(tmpdir(), 'flisk-remote-'));
const env = { ...process.env, HOME: home, FLISK_CONTROL_RELAY: relay, NO_PROXY: '127.0.0.1', no_proxy: '127.0.0.1' };
const run = (...args) => new Promise((done) => {
  const p = spawn(process.execPath, [join(root, 'website/public/remote.mjs'), ...args], { env });
  let out = ''; p.stdout.on('data', (d) => (out += d)); p.stderr.on('data', (d) => (out += d));
  p.on('close', (code) => done({ code, out }));
});
const sleep = (ms) => new Promise((f) => setTimeout(f, ms));

const wrangler = spawn(join(dirname(process.execPath), 'npx'), ['--yes', '--ignore-scripts', 'wrangler@4.175.0', 'dev', '--port', String(port), '--ip', '127.0.0.1'],
  { cwd: join(root, 'website'), detached: true, stdio: ['ignore', 'pipe', 'pipe'], env: { ...process.env, WRANGLER_SEND_METRICS: 'false' } });
let log = ''; wrangler.stdout.on('data', (d) => (log += d)); wrangler.stderr.on('data', (d) => (log += d));
let mac;
try {
  for (let i = 0; ; i++) {
    if (i > 240) throw new Error('wrangler did not start\n' + log);
    if (await fetch(relay + '/remote/').then((x) => x.status === 404, () => false)) break;
    await sleep(500);
  }
  if (process.argv[2]) await real(process.argv[2]); else await pretend();
  console.log('remote test passed');
} catch (e) { console.error(e, '\n' + log.slice(-2000)); process.exitCode = 1; } finally {
  mac?.kill?.();
  try { process.kill(-wrangler.pid); } catch {}
}

async function pretend() {
  const secret = Buffer.from([...Array(20).keys()]), { room, key } = r.derive(secret), code = r.formatCode(secret);
  assert.match((await run('connect', code)).out, /No Mac is waiting/);
  const connect = async () => {
    const ws = new WebSocket(`ws://127.0.0.1:${port}/remote/v1/${room}/host`);
    ws.binaryType = 'arraybuffer';
    ws.seen = [];
    ws.onmessage = (m) => {
      const d = Buffer.from(m.data), box = d.subarray(16), q = JSON.parse(r.unseal(key, box, r.ASK));
      ws.seen.push(q);
      if (q.do === 'press') return ws.close();        // the Mac goes away in the middle of a request
      const to = q.do === 'look' ? Buffer.from('something else') : box;   // an answer that belongs to another request
      const data = q.do === 'picture' ? Buffer.alloc(2_000_000, 1).toString('base64') : undefined;
      ws.send(Buffer.concat([d.subarray(0, 16), r.seal(key, JSON.stringify({ ok: q.do !== 'click', text: `got ${q.do}`, data,
        screen: { look: 7, app: 'Notes', window: 'All', items: [{ id: 1, role: 'button', label: 'New', value: '', secure: false, focused: true }] } }), r.answerTo(to))]));
    };
    await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = no; });
    return ws;
  };
  let ws = await connect();
  const hello = await run('connect', code.toLowerCase(), '--name', 'Test');
  assert.equal(hello.code, 0, hello.out); assert.match(hello.out, /1 button "New" \(focused\)/);
  const click = await run('click', '1');
  assert.equal(click.code, 1); assert.match(click.out, /Not done: got click/);
  assert.deepEqual([ws.seen[0].name, ws.seen[1].seen, ws.seen[1].n > ws.seen[0].n], ['Test', 7, true]);
  const big = await run('picture', join(home, 'p.jpg'));
  assert.equal(big.code, 0, 'a 2.7 MB answer goes through: ' + big.out);
  writeFileSync(join(home, 'plugin.zip'), Buffer.alloc(3_000_000, 2));
  const put = await run('put', join(home, 'plugin.zip'));
  assert.equal(put.code, 0, put.out); assert.equal(ws.seen.at(-1).text, 'plugin.zip'); assert.equal(Buffer.from(ws.seen.at(-1).data, 'base64').length, 3_000_000);
  assert.equal((await run('look')).code, 1, 'an answer to another request is refused');
  ws = await connect();                                // a second connection replaces the first
  assert.equal((await run('scroll', 'down')).code, 0);
  assert.match((await run('press', 'return')).out, /The Mac ended the session/);
  assert.equal((await fetch(`${relay}/remote/v1/${room}/ask`, { method: 'POST', body: Buffer.alloc(6 * 1024 * 1024 + 1) })).status, 413);
  assert.equal((await fetch(`${relay}/remote/v1/nope/ask`, { method: 'POST' })).status, 404);
}

async function real(bin) {
  mac = spawn(bin, ['--remote-test', relay], { env });
  let out = ''; mac.stdout.on('data', (d) => (out += d)); mac.stderr.on('data', (d) => (out += d));
  const until = async (re) => { for (let i = 0; i < 80; i++) { const m = out.match(re); if (m) return m; await sleep(250); } throw new Error(`no ${re} in:\n${out}`); };
  const code = (await until(/code: (\S+)/))[1];
  await until(/connected: true/);
  const hello = run('connect', code);
  await until(/allow: Claude\?/); mac.stdin.write('y\n');
  const h = await hello; assert.equal(h.code, 0, h.out); assert.match(h.out, /Allowed for 5 minutes/);
  console.log(h.out.trim());
  writeFileSync(join(home, 'hello.txt'), 'hello');
  const put = run('put', join(home, 'hello.txt'));
  await until(/confirm: Claude: Save "hello.txt"/); mac.stdin.write('n\n');
  assert.match((await put).out, /did not allow the file/);
  assert.match((await run('open', 'No Such App')).out, /could not find an app/);
  assert.match((await run('stop')).out, /session has ended/);
  assert.equal((await run('look')).code, 1);
}
