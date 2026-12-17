// The demo: a pretend Mac, the bolt and the panel, with the same words the app uses. It does it, asks first, or stops.
(() => {
  const $ = (id) => document.getElementById(id);
  const demo = $('demo'), bolt = $('pointer'), log = $('log'), now = $('now'), ask = $('ask'), stop = $('stop');
  const el = (name) => demo.querySelector(`[data-el="${name}"]`);
  // ai: false is a simple command, which runs without the planning AI.
  const scripts = {
    reply: { app: 'Mail', ai: true, steps: [['click', 'reply', 'Clicked “Reply”.'], ['type', 'draft', 'Hi Maya, Friday at 3 works for me.']],
      at: 'send', ask: 'Click “Send” in Mail?', yes: 'Clicked “Send”.' },
    archive: { app: 'Mail', ai: false, steps: [['click', 'archive', 'Clicked “Archive”.']], end: 'No planning AI was needed.' },
    form: { app: 'Safari', ai: true, steps: [['type', 'name', 'Ada Novak'], ['type', 'city', 'Ljubljana']],
      at: 'book', ask: 'Click “Book” in Safari?', yes: 'Clicked “Book”.' },
    agent: { app: 'Claude', ai: true, steps: [['type', 'prompt', 'run the tests']],
      at: 'prompt', ask: 'Press Return in the “Prompt” field in Claude? It says “run the tests”.', yes: 'Pressed return.' },
  };
  let run = 0; // a new phrase, an answer or Esc stops the one before it
  let script = null;
  let still = false; // true: go straight to the result instead of playing each step
  const wait = (ms) => new Promise((ok) => setTimeout(ok, still ? 0 : ms));
  const show = (mood, label, text) => { demo.dataset.mood = mood; $('state').textContent = label; now.textContent = text; };
  const done = (text) => { const li = document.createElement('li'); li.textContent = text; log.append(li); };
  const unmark = () => demo.querySelectorAll('.hit').forEach((e) => e.classList.remove('hit'));
  const fly = (name) => {
    const box = el(name).getBoundingClientRect(), all = demo.getBoundingClientRect();
    bolt.style.transform = `translate(${box.left - all.left + (box.width > 150 ? Math.min(box.width - 70, 260) : box.width - 10)}px, ${box.top - all.top + box.height / 2 - 23}px)`;
    bolt.style.opacity = 1;
    unmark();
    el(name).classList.add('hit');
  };
  const finish = (label, text) => {
    run++;
    ask.hidden = true;
    stop.disabled = true;
    bolt.style.opacity = 0;
    unmark();
    show('listening', label, text);
  };
  const play = async (button) => {
    const mine = ++run, live = () => mine === run, words = button.textContent.slice(1, -1);
    script = scripts[button.dataset.say];
    document.querySelectorAll('[data-say]').forEach((o) => o.setAttribute('aria-pressed', String(o === button)));
    demo.querySelectorAll('[data-app]').forEach((a) => { a.hidden = a.dataset.app !== script.app; });
    demo.querySelectorAll('.field').forEach((f) => { f.textContent = ''; });
    $('app-name').textContent = script.app;
    log.textContent = '';
    ask.hidden = true;
    stop.disabled = false;
    bolt.style.opacity = 0;
    unmark();
    if (!still) {
      const said = words.split(' ');
      for (let i = 0; i <= said.length; i++) {
        show('listening', 'Listening', said.slice(0, i).join(' ') || 'Say what you want done.');
        await wait(i ? 130 : 350);
        if (!live()) return;
      }
      await wait(450);
      if (!live()) return;
    }
    if (script.ai) {
      show('thinking', 'Thinking', 'Working it out...');
      await wait(900);
      if (!live()) return;
    }
    for (const [kind, name, text] of script.steps) {
      show('acting', 'Working', kind === 'type' ? 'Typing' : text);
      fly(name);
      await wait(700);
      if (!live()) return;
      if (kind === 'type') {
        for (const c of text) {
          el(name).textContent += c;
          await wait(32);
          if (!live()) return;
        }
      }
      done(kind === 'type' ? 'Typed it.' : text);
      await wait(250);
      if (!live()) return;
    }
    if (!script.ask) return finish('Done', script.end);
    fly(script.at);
    show('asking', 'Shall I?', script.ask);
    ask.hidden = false;
  };
  const buttons = document.querySelectorAll('[data-say]');
  buttons.forEach((b) => b.addEventListener('click', () => {
    still = matchMedia('(prefers-reduced-motion: reduce)').matches;
    $('live').setAttribute('aria-live', 'polite');
    play(b);
    // On a phone the Mac is below the phrases, so bring it into view.
    if (demo.getBoundingClientRect().bottom > innerHeight) demo.scrollIntoView({ block: 'nearest' });
  }));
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
    if (answer === 'yes') { done(script.yes); finish('Done', 'You said yes.'); }
    if (answer === 'no') finish('Stopped', 'OK, I did not do it.');
  });
  const halt = () => { if (!stop.disabled) finish('Stopped', 'You stopped it. Nothing was sent.'); };
  stop.addEventListener('click', halt);
  let esc = 0; // when Esc was last pressed
  addEventListener('keydown', (e) => {
    if (e.key !== 'Escape' || e.repeat) return;
    if (e.timeStamp - esc < 600) halt();
    esc = e.timeStamp;
  });

  document.querySelectorAll('[data-copy]').forEach((b) => b.addEventListener('click', async () => {
    const code = b.previousElementSibling;
    const ok = await navigator.clipboard.writeText(code.textContent).then(() => true, () => false);
    if (!ok) getSelection().selectAllChildren(code);
    b.textContent = ok ? 'Copied' : 'Press ⌘C';
    setTimeout(() => { b.textContent = 'Copy'; }, 1800);
  }));
})();
