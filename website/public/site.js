// The example in the opening, the list that shows what the AI reads, and the copy buttons. Nothing here listens or sends.
(() => {
  const $ = (s, root = document) => root.querySelector(s);
  const all = (s, root = document) => [...root.querySelectorAll(s)];
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const wait = (ms) => new Promise((done) => setTimeout(done, ms));

  // The light behind the windows
  const art = $('#art'), draw = window.fliskArt && window.fliskArt(art);
  let voice = 0, loud = 0, clock = 4, last = 0, seen = true, ticking = false;
  const frame = (now) => {
    ticking = false;
    if (last) clock += Math.min(now - last, 60) / 1000;
    last = now;
    voice += (loud - voice) * 0.05;
    draw(clock, voice);
    if (seen && !still.matches && !document.hidden) tick();
  };
  const tick = () => { if (draw && !ticking) { ticking = true; requestAnimationFrame(frame); } };
  if (draw) {
    new IntersectionObserver(([e]) => { seen = e.isIntersecting; last = 0; if (seen) tick(); }).observe(art);
    document.addEventListener('visibilitychange', () => { last = 0; tick(); });
    addEventListener('resize', tick);
    still.addEventListener('change', tick);
    tick();
  } else art.remove();

  // The example: it plays up to the question, and then it waits for the visitor, as the app does
  const scene = $('#scene'), bolt = $('#bolt'), again = $('#again'), told = $('#told');
  const one = (list, name, key) => list.forEach((x) => x.classList.toggle('on', x.dataset[key] === name));
  const mail = (name) => one(all('[data-mail]', scene), name, 'mail');
  const hud = (name) => one(all('[data-hud]', scene), name, 'hud');
  const mood = (name) => { one(all('[data-mood]', bolt), name, 'mood'); loud = name === 'listening' ? 1 : 0; };
  const press = async () => { bolt.classList.add('press'); await wait(150); bolt.classList.remove('press'); };
  let patience, round = 0;
  const open = (yes) => all('[data-answer]', scene).forEach((b) => { b.disabled = !yes; });
  const ask = () => {
    hud('ask'); mood('asking'); open(true);
    patience = setTimeout(() => { void answer('no'); }, 30000);      // the app gives up after 30 seconds too
  };
  const answer = async (a) => {
    clearTimeout(patience);
    const held = scene.contains(document.activeElement);
    open(false);
    if (a === 'yes') { mood('acting'); await press(); mail('sent'); hud('done'); told.textContent = 'Sent.'; }
    else { hud('no'); told.textContent = 'Okay. I did not do that.'; }
    mood('listening'); loud = 0; bolt.dataset.at = 'rest';
    again.hidden = false;
    if (held) again.focus({ preventScroll: true });
  };
  const play = async () => {
    const me = ++round, typed = $('[data-mail="typed"]', scene);
    again.hidden = true; open(false); told.textContent = '';
    const steps = [
      [900, () => { mail('read'); bolt.dataset.at = 'rest'; mood('listening'); hud('listen0'); }],
      [900, () => hud('listen1')],
      [1300, () => hud('listen2')],
      [900, () => { hud('think'); mood('thinking'); }],
      [750, () => { hud('reply'); mood('acting'); bolt.dataset.at = 'reply'; }],
      [500, () => { void press(); mail('empty'); }],
      [650, () => { hud('type'); bolt.dataset.at = 'field'; }],
      [1350, () => { typed.classList.add('typing', 'on'); }],
      [550, () => { typed.classList.remove('typing'); mail('typed'); bolt.dataset.at = 'send'; }],
      [0, ask],
    ];
    for (const [ms, step] of steps) { if (me !== round) return; step(); await wait(ms); }
  };
  scene.addEventListener('click', (e) => { const b = e.target.closest('[data-answer]'); if (b) void answer(b.dataset.answer); });
  scene.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !$('[data-answer]', scene).disabled) void answer('no'); });
  again.addEventListener('click', () => { void play(); });
  mail('read'); hud('listen0'); mood('listening'); bolt.dataset.at = 'rest';
  const start = new IntersectionObserver(([e]) => { if (e.isIntersecting) { start.disconnect(); void play(); } }, { threshold: 0.4 });
  start.observe(scene);

  // Point at a line of the list, and the window shows which control it is
  const box = $('#box'), lines = all('#list button');
  const point = (b) => { lines.forEach((x) => x.classList.toggle('on', x === b)); box.dataset.box = b.dataset.box; };
  lines.forEach((b) => ['pointerenter', 'focus', 'click'].forEach((type) => b.addEventListener(type, () => point(b))));

  all('[data-copy]').forEach((b) => b.addEventListener('click', async () => {
    const code = b.previousElementSibling;
    try { await navigator.clipboard.writeText(code.textContent); b.textContent = 'Copied'; }
    catch { getSelection().selectAllChildren(code); b.textContent = 'Press ⌘C'; }
    setTimeout(() => { b.textContent = 'Copy'; }, 2000);
  }));
})();
