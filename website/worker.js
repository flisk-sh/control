// control.flisk.si: static files in public/, served without running this code. Only two things come here:
// /download/* follows the latest GitHub release, and /remote/* is the relay for remote sessions (docs/adr/0003).
import { DurableObject } from 'cloudflare:workers';

const ZIP = 'https://github.com/flisk-sh/control/releases/latest/download/Flisk-Control-macOS.zip';
const MAX_BYTES = 6 * 1024 * 1024;     // one request, for example a file; the Mac's answers have the same limit
const WAIT_MS = 90_000;                // longer than the 60 seconds the person has to press Allow
const ROOM_MS = 9 * 3600_000;          // longer than the longest session (8 hours); then the room closes itself

export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    if (path === '/download/mac') return Response.redirect(ZIP, 302);
    const m = path.match(/^\/remote\/v1\/([0-9a-f]{32})\/(host|ask)$/);
    if (m) {
      const ip = request.headers.get('cf-connecting-ip') ?? 'none';
      if (!(await env.REMOTE_LIMIT.limit({ key: ip })).success) return say(429, 'Too many requests. Wait a minute.');
      return env.ROOMS.get(env.ROOMS.idFromName(m[1])).fetch(request);
    }
    if (path.startsWith('/remote/')) return say(404, 'Not found.');
    return env.ASSETS.fetch(request);
  },
};

/// One room for each code. It passes sealed bytes between one Mac and whoever has the code, and cannot read them.
/// Nothing that passes is stored or logged. The Mac's WebSocket hibernates, so a quiet session costs nothing.
export class Room extends DurableObject {
  waiting = new Map();   // request id -> the function that answers it; an open request keeps this object in memory

  async fetch(request) {
    if (new URL(request.url).pathname.endsWith('/host')) return this.host(request);
    if (request.method !== 'POST') return say(405, 'Send a POST.');
    if (Number(request.headers.get('content-length') ?? 0) > MAX_BYTES) return say(413, 'That is too big. The limit is 6 MB.');
    const body = new Uint8Array(await request.arrayBuffer());
    if (body.length > MAX_BYTES) return say(413, 'That is too big. The limit is 6 MB.');
    const mac = this.ctx.getWebSockets()[0];
    if (!mac) return say(404, 'No Mac is waiting with this code.');
    if (this.waiting.size >= 4) return say(429, 'The Mac is still busy.');

    const id = crypto.randomUUID().replaceAll('-', '');
    const frame = new Uint8Array(16 + body.length);
    frame.set(id.match(/../g).map((h) => Number.parseInt(h, 16)));
    frame.set(body, 16);
    return new Promise((done) => {
      const timer = setTimeout(() => this.answer(id, say(504, 'The Mac did not answer in time.')), WAIT_MS);
      this.waiting.set(id, (r) => { clearTimeout(timer); done(r); });
      try { mac.send(frame); } catch { this.answer(id, say(502, 'The connection to the Mac was lost.')); }
    });
  }

  async host(request) {
    if (request.headers.get('upgrade') !== 'websocket') return say(426, 'Open a WebSocket.');
    // The Mac connects again after a network change, before the old connection is known to be dead: the new one wins.
    for (const old of this.ctx.getWebSockets()) old.close(4000, 'replaced');
    if (!(await this.ctx.storage.getAlarm())) await this.ctx.storage.setAlarm(Date.now() + ROOM_MS);
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    return new Response(null, { status: 101, webSocket: client });
  }

  answer(id, response) {
    const done = this.waiting.get(id);
    this.waiting.delete(id);
    done?.(response);
  }

  webSocketMessage(ws, data) {
    if (typeof data === 'string' || data.byteLength <= 16 || data.byteLength > MAX_BYTES + 16) return;
    const id = [...new Uint8Array(data, 0, 16)].map((b) => b.toString(16).padStart(2, '0')).join('');
    this.answer(id, new Response(data.slice(16), { headers: { 'content-type': 'application/octet-stream', 'cache-control': 'no-store' } }));
  }

  webSocketClose(ws) {
    // A replaced connection must not end requests that its successor can still answer.
    if (this.ctx.getWebSockets().some((o) => o !== ws && o.readyState === WebSocket.OPEN)) return;
    for (const id of [...this.waiting.keys()]) this.answer(id, say(502, 'The Mac ended the session.'));
  }

  async alarm() {
    for (const ws of this.ctx.getWebSockets()) ws.close(4001, 'expired');
    await this.ctx.storage.deleteAll();
  }
}

function say(status, text) {
  return new Response(text + '\n', { status, headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' } });
}
