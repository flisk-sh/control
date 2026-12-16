// The demo: the bolt, a pretend mail window and the outcomes the app has: do it, ask first, stop.
(() => {
  const $ = (id) => document.getElementById(id);
  const demo = $('demo'), bolt = $('pointer'), log = $('log'), ask = $('ask');
  const el = (name) => demo.querySelector(`[data-el="${name}"]`);
  let run = 0; // a new phrase stops the one before it
  let still = false; // true: go straight to the result instead of playing each step
  const wait = (ms) => new Promise((ok) => setTimeout(ok, still ? 0 : ms));
  const state = (text) => { $('state').textContent = text; };
  const step = (text) => { const li = document.createElement('li'); li.textContent = text; log.append(li); };
  const unmark = () => demo.querySelectorAll('.hit').forEach((e) => e.classList.remove('hit'));
  const fly = (name) => {
    const box = el(name).getBoundingClientRect(), app = bolt.parentElement.getBoundingClientRect();
    bolt.style.transform = `translate(${box.left - app.left + Math.min(box.width - 14, 150)}px, ${box.top - app.top + box.height / 2 - 8}px)`;
    unmark();
    el(name).classList.add('hit');
  };
  const type = async (words, live) => {
    for (const c of words) {
      if (!live()) return;
      el('text').textContent += c;
      await wait(35);
    }
  };
  const scripts = {
    async reply(live) {
      state('Thinking');
      await wait(700);
      if (!live()) return;
      state('Acting'); step('Click Reply'); fly('reply');
      await wait(900);
      if (!live()) return;
      step('Type the reply'); fly('draft');
      await wait(600);
      await type('Hi Maya, Friday at 3 works for me.', live);
      await wait(300);
      if (!live()) return;
      fly('send'); state('Asking'); step('Click “Send” in Mail?'); ask.hidden = false;
    },
    async archive(live) {
      state('Acting'); fly('archive'); step('Click Archive');
      await wait(700);
      if (live()) { state('Done'); step('Done, and no AI was used'); }
    },
    async stop(live) {
      state('Thinking');
      await wait(600);
      if (!live()) return;
      state('Acting'); step('Click Reply'); fly('reply');
      await wait(800);
      if (!live()) return;
      step('Type the reply'); fly('draft');
      await wait(500);
      await type('Yes, see', live);
      if (live()) { state('Stopped'); step('You pressed Esc twice. Nothing was sent.'); unmark(); }
    },
  };
  const buttons = document.querySelectorAll('[data-say]');
  const play = (b) => {
    const mine = ++run;
    buttons.forEach((o) => o.setAttribute('aria-pressed', String(o === b)));
    ask.hidden = true;
    log.textContent = '';
    el('text').textContent = '';
    unmark();
    $('heard').textContent = b.textContent;
    scripts[b.dataset.say](() => mine === run);
  };
  buttons.forEach((b) => b.addEventListener('click', () => { still = false; log.setAttribute('aria-live', 'polite'); play(b); }));
  // Plays once by itself when it comes into view, unless the visitor already started it.
  const seen = new IntersectionObserver((e) => {
    if (!e.some((x) => x.isIntersecting)) return;
    seen.disconnect();
    still = matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (!run) play(buttons[0]);
  }, { threshold: 0.4 });
  seen.observe(demo);
  ask.addEventListener('click', (e) => {
    const answer = e.target.dataset.answer;
    if (!answer) return;
    ask.hidden = true;
    state(answer === 'yes' ? 'Done' : 'Stopped');
    step(answer === 'yes' ? 'Sent' : 'OK, I did not send it');
  });

  document.querySelectorAll('[data-copy]').forEach((b) => b.addEventListener('click', async () => {
    const code = b.previousElementSibling;
    const ok = await navigator.clipboard.writeText(code.textContent).then(() => true, () => false);
    if (!ok) getSelection().selectAllChildren(code);
    b.textContent = ok ? 'Copied' : 'Press ⌘C';
    setTimeout(() => { b.textContent = 'Copy'; }, 1800);
  }));
})();
