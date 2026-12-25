// Real browsers, the real Mac program and a stand-in for the AI. Checks what the pages saw, not what we say we did.
//   node scripts/browser-test.mjs ["Google Chrome" Safari]     macOS, after scripts/compile.sh, with Accessibility allowed
import { createServer } from 'node:http';
import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const root = new URL('..', import.meta.url).pathname, out = join(root, 'build/browser-test'), port = 18931;
mkdirSync(out, { recursive: true });
const A = `http://localhost:${port}/a`, B = `http://127.0.0.1:${port}/b`;      // two hosts, so two sites
const PRIVATE = 'Zebra Bank Statement';
const sleep = (ms) => new Promise((f) => setTimeout(f, ms));
let hits = [], prompts = [], delay = 0, answer = 'n';

const page = (title, body) => `<!doctype html><title>${title}</title><h1>${title}</h1>${body}`;
const server = createServer(async (q, s) => {
  let raw = ''; for await (const c of q) raw += c;
  const html = (t) => s.writeHead(200, { 'content-type': 'text/html' }).end(t);
  if (q.url === '/a') return html(page('Test page', `<p id=n>0</p>
    <button onclick="hit('counter');n.textContent=++c">Counter</button> <button onclick="hit('idle')">Idle</button>
    <button onclick="hit('slow');setTimeout(()=>n.textContent='slow '+ ++c,600)">Slow</button> <label>Note <input id=i oninput="hit('note='+i.value)"></label>
    <script>let c=0;const hit=(x)=>fetch('/hit?'+encodeURIComponent(x))</script>`));
  if (q.url === '/b') return html(page(PRIVATE, '<button onclick="fetch(\'/hit?private\')">Counter</button>'));
  if (q.url === '/quokka') return html(page('Quokka', '<button onclick="fetch(\'/hit?quokka\')">Meet</button>'));
  if (q.url === '/long') return html(page('Long page', Array.from({ length: 3000 }, (_, i) => `<a href="#${i}">Line ${i}</a> `).join('')));
  if (q.url.startsWith('/hit?')) { hits.push(decodeURIComponent(q.url.slice(5))); return s.writeHead(204).end(); }
  if (q.url === '/v1/messages') {
    const text = JSON.parse(raw).messages[0].content;
    prompts.push(raw);
    const id = Number(text.match(/^\[(\d+)\] button "Counter"/m)?.[1]);
    const steps = prompts.length > 1 || !id ? [{ do: 'done', text: 'Stub done.' }] : [{ do: 'click', id }, { do: 'done', text: 'Stub clicked.' }];
    await sleep(delay);
    return s.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify({ id: 'm', type: 'message', role: 'assistant', model: 'stub',
      content: [{ type: 'text', text: JSON.stringify({ steps }) }], stop_reason: 'end_turn', usage: { input_tokens: 1, output_tokens: 1 } }));
  }
  s.writeHead(404).end();
}).listen(port);

writeFileSync(join(out, 'key'), 'stub-key');
const say = (words, ...flags) => new Promise((done) => {
  const p = spawn(join(root, 'build/bin/FliskControl'), ['--say', words, '--base-url', `http://localhost:${port}`, '--key-file', join(out, 'key'), ...flags], { stdio: ['pipe', 'pipe', 'pipe'] });
  let t = ''; p.stdout.on('data', (d) => (t += d)); p.stderr.on('data', (d) => (t += d));
  const limit = setTimeout(() => { t += '\nstopped after 45 seconds'; p.kill('SIGKILL'); }, 45000);
  p.stdin.end(answer + '\n');          // the person's answer, if the app asks before a click
  p.on('close', (code) => { clearTimeout(limit); done({ code, t }); });
});
const shot = (name) => { try { execFileSync('/usr/sbin/screencapture', ['-x', '-t', 'jpg', join(out, `${name}.jpg`)], { timeout: 10000 }); } catch {} };
let failed = 0;
const check = (name, ok, more = '') => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : '\n     ' + String(more).trim().replaceAll('\n', '\n     ')}`); if (!ok) { failed++; shot(name.replace(/\W+/g, '-')); } };
const fresh = (reply = 'n') => { hits = []; prompts = []; delay = 0; answer = reply; };

for (const app of process.argv.length > 2 ? process.argv.slice(2) : ['Google Chrome', 'Safari']) {
  console.log(`== ${app}`);
  const show = async (url, wait = 2500) => { execFileSync('/usr/bin/open', ['-a', app, ...(url ? [url] : [])], { timeout: 30000 }); await sleep(wait); };
  // Chrome is started by its own program: `open` never returned on GitHub's Macs, and these flags skip its welcome pages.
  if (app === 'Google Chrome') { spawn(`/Applications/${app}.app/Contents/MacOS/${app}`, ['--no-first-run', '--no-default-browser-check', `--user-data-dir=${join(out, 'chrome')}`, B], { stdio: 'ignore', detached: true }).unref(); await sleep(20000); shot('Chrome-start'); }
  else await show('', 8000);
  await show(B, 4000); await show(A, 4000);
  shot(app.replace(' ', '-'));

  fresh(); let r = await say('make the number on this page one higher');
  check(`${app}: the AI saw the page`, prompts[0]?.includes('Counter'), r.t);
  check(`${app}: the AI saw no other tab`, prompts.length > 0 && !prompts.join().includes('Zebra'), prompts[0]);
  check(`${app}: a button the person did not name is asked about, and a no clicks nothing`, /confirm: Click "Counter"/.test(r.t) && hits.length === 0, r.t + hits);
  fresh('y'); r = await say('make the number on this page one higher');
  check(`${app}: after a yes the planned click lands once`, hits.join() === 'counter', r.t + hits);

  fresh(); r = await say('click counter');
  check(`${app}: a named click lands and is not refused`, hits.join() === 'counter' && /finished: Clicked/.test(r.t), r.t + hits);
  fresh(); r = await say('click idle');
  check(`${app}: a click that changes nothing is reported`, hits.join() === 'idle' && /no change/.test(r.t), r.t + hits);
  fresh(); r = await say('click slow');
  check(`${app}: a slow page counts as changed`, hits.join() === 'slow' && !/no change/.test(r.t), r.t + hits);

  fresh('y'); r = await say('make the number on this page one higher', '--site', 'localhost');
  check(`${app}: --site acts on its page`, hits.join() === 'counter', r.t + hits);
  fresh('y'); delay = 6000;
  const going = say('make the number on this page one higher');
  for (let i = 0; i < 40 && !prompts.length; i++) await sleep(250);
  await show(B, 0); r = await going;
  check(`${app}: another tab while it thinks stops the click`, prompts.length > 0 && hits.length === 0, r.t + hits);
  fresh('y'); await sleep(1500); r = await say('make the number on this page one higher', '--site', 'localhost');
  check(`${app}: --site refuses another page and tells the AI nothing`, r.code !== 0 && hits.length + prompts.length === 0, r.t + hits + prompts);

  await show(new URL('/quokka', A).href, 3000); await show(new URL('/long', A).href, 5000);
  fresh(); const tab = await say('click Quokka'); await sleep(1500);
  r = await say('click meet');
  check(`${app}: a tab is found by name behind a very long page, without the AI`, hits.join() === 'quokka' && prompts.length === 0, tab.t + r.t + hits);
}
server.close();
console.log(failed ? `${failed} FAILED` : 'browser test passed');
process.exit(failed ? 1 : 0);
