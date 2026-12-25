// The stories on the page. Every answer and every time below was measured with the app's own model
// (`opengrammar-eval`, Gemma 4 E4B on an M1 Pro).
(() => {
  'use strict';
  const { Stage, still, pointer } = window.OpenGrammar;
  const $ = (selector, root = document) => root.querySelector(selector);
  const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
  const between = (value, low, high) => Math.min(Math.max(value, low), high);
  const smooth = (t) => t * t * (3 - 2 * t);

  const show = (stage, nodes, from) => { nodes.forEach((node) => node.classList.add('on')); stage.show(nodes, from); };
  const hide = (stage, nodes, into) => { nodes.forEach((node) => node.classList.remove('on')); stage.hide(nodes, into); };

  /// A mouse that glides over a stage.
  class Mouse {
    constructor(node, desk) { Object.assign(this, { node, desk }); }
    at(x, y, milliseconds = 650) {
      const box = this.desk.getBoundingClientRect();
      this.node.style.transitionDuration = `${milliseconds}ms, 200ms`;
      this.node.style.transform = `translate(${x - box.left}px, ${y - box.top}px)`;
    }
    see(isSeen) { this.node.classList.toggle('on', isSeen); }
    press() {
      this.node.classList.add('down');
      setTimeout(() => this.node.classList.remove('down'), 160);
    }
  }

  // MARK: - The headline: a lens that corrects what it passes

  const hero = new Stage($('.hero'), { fade: [0, 1], thickness: 14 });
  {
    const headline = $('.headline'), lens = $('.lens');
    let at = still ? 1.06 : -0.06, speed = 0, isOver = false, idle = 0;
    headline.addEventListener('pointerenter', () => { isOver = true; });
    headline.addEventListener('pointerleave', () => { isOver = false; idle = 0; });
    hero.onStep = (seconds) => {
      const box = headline.getBoundingClientRect(), wide = lens.offsetWidth;
      if (!still) {
        idle += seconds;
        // Over in four seconds, a long rest, and back.
        const t = Math.max(idle - 0.9, 0) % 17;
        let goal = -0.06 + 1.12 * (t < 4.2 ? smooth(t / 4.2) : t < 13 ? 1 : smooth(Math.max(1 - (t - 13) / 2.4, 0)));
        if (isOver && pointer.moved) goal = between((pointer.x - box.left) / box.width, -0.06, 1.06);
        speed += ((goal - at) * 90 - speed * 17) * seconds;
        at += speed * seconds;
      }
      lens.dataset.thickness = wide * 0.23;
      const x = at * box.width;
      lens.style.transform = `translate(${x - wide / 2}px, -50%)`;
      // The lens already shows the corrected text. The seam hides in its far edge.
      hero.split = box.left - hero.element.getBoundingClientRect().left + x + wide * 0.42;
    };
  }

  // MARK: - The panel

  // `{}` marks what changed, as the app marks it. The numbers are the milliseconds to the first
  // word and to the last one.
  const SCENES = {
    note: {
      window: 'New message', meta: 'To: Sam', opens: 'correct', canReplace: true, language: 'Spanish',
      text: ['', 'Hey Sam, I definately think we should of asked them ealier. Its to late now.', ''],
      rest: ['I will write to them today and ask what is still possible. Maybe they can move us to the next round.', 'Talk soon,\nJo'],
      answers: {
        correct: ["Hey Sam, I {definitely} think we should {have} asked them {earlier}. {It's} to{o} late now.", 239, 709, 5],
        translate: ['Hola Sam, definitivamente creo que debimos haberles preguntado antes. Ya es muy tarde.', 178, 615],
        explain: ['The speaker agrees that they should have asked someone sooner, but now it is too late.\nThis suggests a missed opportunity or a decision point has passed.', 159, 826],
        formal: ['I believe we should have inquired with them sooner; it is now too late.', 164, 619],
        neutral: ["Sam, I definitely think we should have asked them earlier. It's too late now.", 172, 568],
        casual: ["Hey Sam, I totally think we should have asked them sooner. It's too late now.", 158, 574],
        concise: ['We should have asked them earlier; it is too late now.', 165, 443],
      },
    },
    message: {
      window: 'Inbox', meta: 'From: Lucía', opens: 'translate', language: 'English',
      text: ['Hola:\n', '¿Podemos pasar la reunión al jueves? Ese día estará todo el equipo.', ''],
      rest: ['La sala grande está libre por la mañana. Si os va bien, la reservo hoy mismo.', 'Un saludo,\nLucía'],
      answers: {
        correct: ['¿Podemos pasar la reunión al jueves? Ese día estará todo el equipo.', 159, 513, 0],
        translate: ['Can we move the meeting to Thursday? The whole team will be available that day.', 156, 507],
        explain: ['The speaker is suggesting they reschedule the meeting to Thursday because the entire team will be available then.', 156, 543],
        formal: ['¿Sería posible reprogramar la reunión para el jueves? Ese día estará presente todo el equipo.', 161, 609],
        neutral: ['¿Podríamos mover la reunión al jueves? Ese día estará todo el equipo.', 167, 525],
        casual: ['¿Podemos mover la reunión al jueves? Ese día estará todo el equipo.', 158, 496],
        concise: ['¿Podemos pasar la reunión al jueves? Estará todo el equipo.', 166, 496],
      },
    },
    word: {
      window: 'Release notes', meta: 'Version 4.0', opens: 'explain', language: 'Spanish',
      text: ['We are ', 'sunsetting', ' the old API at the end of the quarter.'],
      rest: ['Requests to the old addresses will keep working until then. New projects should start with the new ones, which are faster and easier to test.', 'You will find your keys on the account page.'],
      answers: {
        correct: ['sunsetting', 95, 132, 0],
        translate: ['cese de actividad', 94, 171],
        explain: ['Discontinuing or phasing out something old.\nWe are sunsetting the old API at the end of the quarter.\nRetiring, decommissioning', 701, 1314],
        formal: ['Discontinuation', 134, 193],
        neutral: ['Sunsetting', 92, 129],
        casual: ['winding down', 89, 129],
        concise: ['Sunsetting', 93, 132],
      },
    },
    chat: {
      window: 'New message', meta: 'To: Dr. Meyer', opens: 'correct', canReplace: true, language: 'Spanish',
      text: ['', 'hey can u send me the file asap, need it for the meeting', ''],
      rest: ['It is the one with the numbers from last week.', 'Jo'],
      then: ['formal', 'neutral', 'casual'], ends: 'formal',
      answers: {
        correct: ['{Hey,} can {you} send me the file {ASAP?} {Need} it for the meeting{.}', 159, 541, 5],
        translate: ['Hola, ¿puedes enviarme el archivo cuanto antes? Lo necesito para la reunión.', 177, 568],
        explain: ['The speaker is urgently requesting that you send them a file as soon as possible because they need it for an upcoming meeting.', 165, 660],
        formal: ['Could you please send the file as soon as possible? It is required for the meeting.', 197, 652],
        neutral: ['Could you please send me the file as soon as possible? I need it for the meeting.', 154, 545],
        casual: ['Hey, can you send me the file ASAP? I need it for the meeting.', 155, 506],
        concise: ['Send the file ASAP for the meeting.', 156, 318],
      },
    },
    invite: {
      window: 'Inbox', meta: 'From: Priya', opens: 'correct', language: 'Spanish',
      text: ['', "Hi! Could you give a 30 minute talk at our meetup on Saturday morning? We'd love to have you.", ''],
      rest: ['There will be coffee, and about forty people who like to hear how things are made.', 'Best,\nPriya'],
      question: 'Write a polite no',
      answers: {
        correct: ["Hi! Could you give a {30-}minute talk at our meetup on Saturday morning? We'd love to have you.", 268, 918, 1],
        translate: ['¡Hola! ¿Podrías dar una charla de 30 minutos en nuestro encuentro del sábado por la mañana? Nos encantaría contar contigo.', 269, 886],
        explain: ['They are inviting you to give a 30-minute presentation at their meetup this Saturday morning. This is a request for your availability and acceptance of the speaking engagement.', 258, 961],
        formal: ['We would like to invite you to present a 30-minute talk at our meetup this Saturday morning.', 267, 722],
        neutral: ['Would you be available to give a 30-minute talk at our meetup on Saturday morning? We would love to have you.', 266, 883],
        casual: ["Hey! Would you be up for doing a 30-minute talk at our meetup Saturday morning? We'd really love to have you!", 262, 899],
        concise: ['Please give a 30-minute talk at our meetup Saturday morning.', 260, 571],
        ask: ["Thank you so much for the invitation, but unfortunately, I won't be able to make it this Saturday.", 264, 748],
      },
    },
  };
  const ORDER = Object.keys(SCENES);

  const demo = new Stage($('.show'));
  {
    const root = demo.element, desk = $('.desk', root), panel = $('.panel', root);
    const answer = $('.answer', panel), choices = $('.choices', panel), go = $('.go', panel), ask = $('.ask', panel);
    const heading = $('.heading', panel), chips = $$('.chip', panel), result = $('.result', panel), asked = $('.asked', panel);
    const question = $('.question', panel), drop = $('.drop', panel), keys = $('.keys', root);
    const pieces = [panel], tour = $$('.tour button', root);
    const mouse = new Mouse($('.mouse', root), desk);
    let scene, name, isOpen = false, isOver = false;

    const span = (kind, text) => Object.assign(document.createElement('span'), { className: kind, textContent: text });

    /// The window behind the panel, with the first `selected` letters of the text selected.
    function paper(selected, text = scene.text[1], kind = 'sel') {
      const first = document.createElement('p');
      first.append(scene.text[0], span(kind, text.slice(0, selected)), text.slice(selected), scene.text[2]);
      const rest = scene.rest.map((part) => { const node = span('rest', part); return node; });
      $('.text', root).replaceChildren(first, ...rest);
      demo.touch();
    }

    function open(next) {
      name = next;
      scene = SCENES[name];
      $('.name', root).textContent = scene.window;
      $('.meta', root).textContent = scene.meta;
      tour.forEach((button) => button.toggleAttribute('aria-current', button.dataset.scene === name));
    }

    /// Puts the panel below the selected text, as the app does.
    function place() {
      const box = desk.getBoundingClientRect(), em = parseFloat(getComputedStyle(desk).fontSize);
      const lines = $('.sel, .new', root)?.getClientRects();
      if (!lines?.length) return;
      const last = lines[lines.length - 1];
      panel.style.top = `${last.bottom - box.top + em * 1.4}px`;
      panel.style.left = `${between(lines[0].left - box.left - em * 2.2, 0, box.width - panel.offsetWidth)}px`;
    }

    function choose(action) {
      $$('button[data-action]', choices).forEach((button) => button.setAttribute('aria-pressed', button.dataset.action === action));
      const button = $(`[data-action="${action}"]`, choices);
      drop.classList.toggle('on', Boolean(button));
      if (button) Object.assign(drop.style, { left: `${button.offsetLeft}px`, top: `${button.offsetTop}px`, width: `${button.offsetWidth}px`, height: `${button.offsetHeight}px` });
    }

    const TITLES = { explain: 'Meaning', ask: 'Answer', formal: 'Formal', neutral: 'Natural', casual: 'Casual', concise: 'Shorter' };

    const replaces = () => scene.canReplace && !chips[1].hidden;

    /// The round button does what ↩ does: ask, replace or copy.
    function main(icon, name, isReady) {
      $('use', go).setAttribute('href', icon);
      go.setAttribute('aria-label', name);
      go.classList.toggle('ready', isReady);
    }

    /// Writes an answer at the speed of the app.
    async function run(action, wait) {
      const [text, first, total, count] = scene.answers[action];
      const canReplace = Boolean(scene.canReplace) && action !== 'explain';
      const does = canReplace ? ['#return', 'Replace the text'] : ['#copy', 'Copy the answer'];
      choose(action);
      answer.classList.add('busy');
      // A question moves from the field to its answer.
      asked.textContent = action === 'ask' ? scene.question : '';
      asked.hidden = action !== 'ask';
      question.textContent = '';
      ask.classList.remove('typing');
      main(...does, false);
      heading.textContent = action === 'correct' ? 'Checking…' : action === 'translate' ? scene.language : TITLES[action];
      chips.forEach((chip) => { chip.hidden = !canReplace; });
      // The words are all there from the start for the layout of their lines, and appear in turn.
      const lines = text.split('\n').map((line, index) => {
        const node = span(action === 'explain' && index ? 'line side' : 'line', '');
        for (const part of line.split(/(\{[^}]*\})/)) {
          if (part.startsWith('{')) node.append(Object.assign(document.createElement('mark'), { textContent: part.slice(1, -1) }));
          else node.append(part);
        }
        return node;
      });
      await wait(first);
      const words = [];
      for (const line of lines) {
        const walk = document.createTreeWalker(line, NodeFilter.SHOW_TEXT);
        while (walk.nextNode()) words.push(...walk.currentNode.data.split(/(?<=\s)/).map((word) => [walk.currentNode, word]));
      }
      words.forEach(([node]) => { node.data = ''; });
      lines.forEach((line) => { line.hidden = true; });
      result.classList.remove('done');
      result.replaceChildren(...lines);
      for (const [node, word] of words) {
        node.data += word;
        node.parentElement.closest('.line').hidden = false;
        await wait((total - first) / words.length);
      }
      answer.classList.remove('busy');
      if (action === 'correct') heading.textContent = count ? `${count} correction${count > 1 ? 's' : ''}` : 'No mistakes found';
      result.classList.add('done');
      main(...does, true);
    }

    function close(into) {
      if (!isOpen) return;
      isOpen = false;
      panel.inert = true;
      hide(demo, pieces, into);
      demo.touch(300);
    }

    /// What ↩ does: the text is replaced where it stands.
    async function use(wait) {
      const selection = $('.sel', root);
      const target = selection && demo.place(selection);
      go.classList.add('down');
      await wait(170);
      go.classList.remove('down');
      const text = $$('.line', result).map((line) => line.textContent).join('\n');
      if (replaces()) paper(text.length, text, 'new');
      close(target);
      await wait(1900);
      paper(0, replaces() ? text : undefined);
    }

    /// Time to read. It stands still while the mouse is on the panel.
    async function rest(milliseconds, wait) {
      for (let left = milliseconds; left > 0; left -= isOver ? 0 : 100) await wait(100);
    }

    async function appear(wait) {
      const length = scene.text[1].length;
      close();
      hide(demo, [keys]);
      paper(0);
      await wait(500);
      // The whole selection is measured first, for the way of the mouse.
      paper(length);
      const lines = [...$('.sel', root).getClientRects()], ends = lines[lines.length - 1];
      paper(0);
      mouse.see(true);
      mouse.at(lines[0].left - 1, lines[0].top + lines[0].height * 0.55, 700);
      await wait(800);
      const time = between(length * 14, 260, 850);
      mouse.at(ends.right, ends.top + ends.height * 0.55, time);
      for (let t = 0; t < time; t += 25) {
        paper(Math.round(length * smooth(t / time)));
        await wait(25);
      }
      paper(length);
      place();
      await wait(260);
      mouse.at(ends.right + 60, ends.bottom + 220, 900);
      mouse.see(false);
      const box = desk.getBoundingClientRect();
      Object.assign(keys.style, { left: `${between(lines[0].left - box.left, 0, box.width - keys.offsetWidth)}px`, top: `${ends.bottom - box.top + 14}px` });
      const [, , w, h] = demo.place(keys), [x, y] = demo.place(keys);
      show(demo, [keys], [x, y, h * 0.7, h * 0.7]);
      await wait(330);
      for (const key of $$('kbd', keys)) {
        key.classList.add('down');
        await wait(110);
        key.classList.remove('down');
        await wait(110);
      }
      await wait(90);
      question.textContent = '';
      ask.classList.remove('typing');
      asked.hidden = true;
      result.replaceChildren();
      isOpen = true;
      panel.inert = false;
      hide(demo, [keys]);
      show(demo, pieces, [x, y, w, h]);
    }

    async function tell(wait) {
      await appear(wait);
      await run(scene.opens, wait);
      if (scene.question) {
        await rest(1500, wait);
        ask.classList.add('typing');
        main('#up', 'Ask', true);
        for (let i = 1; i <= scene.question.length; i++) {
          question.textContent = scene.question.slice(0, i);
          await wait(55);
        }
        await wait(350);
        go.classList.add('down');
        await wait(140);
        go.classList.remove('down');
        await run('ask', wait);
      }
      for (const tone of scene.then ?? []) {
        await rest(1500, wait);
        ask.classList.add('tab');
        await wait(130);
        ask.classList.remove('tab');
        await run(tone, wait);
      }
      await rest(3000, wait);
      if (scene.ends) {
        await run(scene.ends, wait);
        await rest(1600, wait);
      }
      await use(wait);
      await wait(600);
    }

    const next = () => ORDER[(ORDER.indexOf(name) + 1) % ORDER.length];
    const start = (from) => demo.play(async (wait) => {
      for (let at = from; ; at = next()) {
        open(at);
        if (still) {
          paper(scene.text[1].length);
          place();
          isOpen = true;
          panel.inert = false;
          show(demo, pieces);
          return run(scene.question ? 'ask' : scene.opens, wait);
        }
        await tell(wait);
      }
    });

    choices.addEventListener('click', (event) => {
      const { action } = event.target.closest('button')?.dataset ?? {};
      if (action && isOpen) demo.play(async (wait) => {
        await run(action, wait);
        if (still) return;
        await rest(9000, wait);
        close();
        await wait(700);
        start(next());
      });
    });
    const isReady = () => isOpen && !answer.classList.contains('busy');
    for (const button of [go, chips[1]]) button.addEventListener('click', () => {
      if (!isReady()) return;
      demo.play(async (wait) => {
        // Pressed while the demo types its question.
        if (ask.classList.contains('typing')) {
          await run('ask', wait);
          await rest(3000, wait);
        }
        await use(wait);
        start(next());
      });
    });
    chips[0].addEventListener('click', () => {
      if (!isReady()) return;
      navigator.clipboard.writeText($$('.line', result).map((line) => line.textContent).join('\n'));
      close();
      demo.play(async (wait) => { await wait(900); start(next()); });
    });
    tour.forEach((button) => button.addEventListener('click', () => {
      start(button.dataset.scene);
      const box = desk.getBoundingClientRect();
      if (box.top < 0) desk.scrollIntoView({ behavior: still ? 'auto' : 'smooth', block: 'start' });
    }));
    panel.addEventListener('pointerenter', (event) => { isOver = event.pointerType === 'mouse'; });
    panel.addEventListener('pointerleave', () => { isOver = false; });
    new ResizeObserver(() => { if (isOpen) { place(); choose($('[aria-pressed="true"]', choices)?.dataset.action); } }).observe(desk);
    panel.inert = true;
    open('note');
    paper(0);
    start('note');
  }

  // MARK: - While typing

  const live = new Stage($('.live'));
  {
    const root = live.element, desk = $('.desk', root), typed = $('.typed', root);
    const card = $('.card', root), badge = $('.badge', root), fix = $('.fix', card);
    const mouse = new Mouse($('.mouse', root), desk);
    const TEXT = ['I ', ['definately', 'definitely', 'red'], ' think we should ', ['of', 'have', 'blue'], ' asked them ', ['ealier', 'earlier', 'red'], ', but ', ['its', 'it’s', 'blue'], ' fine.'];
    let words = [];

    function lay(length) {
      words = [];
      let left = length;
      const parts = TEXT.map((part) => {
        const isWord = Array.isArray(part), text = (isWord ? part[0] : part).slice(0, Math.max(left, 0));
        left -= (isWord ? part[0] : part).length;
        if (!isWord) return text;
        const node = Object.assign(document.createElement('span'), { className: `word ${part[2]}`, textContent: text });
        words.push({ node, part });
        return node;
      });
      typed.replaceChildren(...parts, Object.assign(document.createElement('i'), { className: 'caret' }));
      live.touch();
    }

    async function line(node, wait) {
      for (let i = 1; i <= 12; i++) {
        node.dataset.line = smooth(i / 12);
        live.touch();
        await wait(18);
      }
    }

    function put({ node, part }) {
      const box = desk.getBoundingClientRect(), word = node.getBoundingClientRect();
      fix.innerHTML = '';
      fix.append(Object.assign(document.createElement('s'), { textContent: part[0] }), ' → ', Object.assign(document.createElement('b'), { textContent: part[1] }));
      card.style.left = `${between(word.left - box.left - 10, 0, box.width - card.offsetWidth)}px`;
      card.style.top = `${word.bottom - box.top + 10}px`;
    }

    const count = () => { $('b', badge).textContent = words.filter(({ node }) => node.dataset.line).length; };

    live.play(async (wait) => {
      const length = TEXT.flat().length && TEXT.reduce((sum, part) => sum + (Array.isArray(part) ? part[0] : part).length, 0);
      if (still) {
        lay(length);
        words.forEach(({ node }) => { node.dataset.line = 1; });
        count();
        put(words[0]);
        return show(live, [card, badge]);
      }
      for (;;) {
        hide(live, [card, badge]);
        lay(0);
        await wait(900);
        for (let i = 1; i <= length; i++) {
          lay(i);
          await wait(30 + 34 * Math.abs(Math.sin(i * 12.9)));
        }
        await wait(450);
        for (const { node } of words) await line(node, wait);
        count();
        show(live, [badge]);
        await wait(700);
        mouse.see(true);
        for (const word of words) {
          const box = word.node.getBoundingClientRect();
          mouse.at(box.left + box.width * 0.5, box.top + box.height * 0.6, 620);
          await wait(760);
          put(word);
          show(live, [card], live.place(word.node));
          await wait(620);
          const target = fix.getBoundingClientRect();
          mouse.at(target.left + target.width * 0.72, target.top + target.height * 0.62, 420);
          await wait(word === words[0] ? 900 : 520);
          mouse.press();
          fix.classList.add('down');
          await wait(140);
          fix.classList.remove('down');
          hide(live, [card], live.place(word.node));
          word.node.textContent = word.part[1];
          delete word.node.dataset.line;
          word.node.classList.add('new');
          count();
          live.touch();
          if (word === words[3]) hide(live, [badge]);
          await wait(420);
          word.node.classList.remove('new');
          live.touch();
        }
        mouse.see(false);
        await wait(3200);
      }
    });
  }

  // MARK: - Text in a picture

  const sign = new Stage($('.sign'));
  {
    const root = sign.element, desk = $('.desk', root), photo = $('.photo', root), marked = $('.marked', root);
    const box = $('.answer', root), result = $('.result', root), mouse = new Mouse($('.mouse', root), desk);
    const LINES = ['Closed for holidays', "We'll be back on September 2nd", 'Have a nice summer!'];
    // Where the text is in the picture.
    const FRAME = [0.155, 0.325, 0.575, 0.645];
    photo.addEventListener('load', () => sign.touch());

    function mark(part) {
      const { width, height } = photo.getBoundingClientRect(), [x, y, right, bottom] = FRAME;
      Object.assign(marked.style, { left: `${x * width}px`, top: `${y * height}px`, width: `${(right - x) * width * part}px`, height: `${(bottom - y) * height * part}px` });
      marked.classList.toggle('on', part > 0);
      sign.touch();
    }

    sign.play(async (wait) => {
      for (;;) {
        hide(sign, [box]);
        mark(0);
        const lines = LINES.map((text) => Object.assign(document.createElement('span'), { className: 'line', textContent: text }));
        result.replaceChildren(...lines);
        if (still) {
          mark(1);
          result.classList.add('done');
          return show(sign, [box]);
        }
        await wait(1000);
        const place = photo.getBoundingClientRect(), point = (x, y, time) => mouse.at(place.left + x * place.width, place.top + y * place.height, time);
        mouse.see(true);
        point(FRAME[0], FRAME[1], 700);
        await wait(850);
        point(FRAME[2], FRAME[3], 800);
        for (let t = 0; t <= 800; t += 20) {
          mark(Math.max(smooth(t / 800), 0.01));
          await wait(20);
        }
        await wait(250);
        lines.forEach((line) => { line.style.opacity = 0; });
        show(sign, [box], sign.place(marked));
        mouse.see(false);
        await wait(158);
        for (const line of lines) {
          line.style.opacity = 1;
          await wait(140);
        }
        await wait(5200);
        hide(sign, [box], sign.place(marked));
        await wait(260);
      }
    });
  }

  // MARK: - The mark as a lens

  const end = new Stage($('.end'));
  {
    let x = null, y = null;
    end.mark = [0, 0, 1, 0];
    end.onStep = (seconds) => {
      const box = end.element.getBoundingClientRect(), text = $('.huge').getBoundingClientRect();
      const size = Math.min(text.height * 1.12, box.width * 0.62), t = end.clock / 1000;
      const isOver = pointer.moved && pointer.y > box.top && pointer.y < box.bottom;
      const goal = still ? [box.width * 0.62, box.height * 0.5] : isOver
        ? [pointer.x - box.left, pointer.y - box.top]
        : [box.width / 2 + Math.cos(t * 0.42) * text.width * 0.36, box.height / 2 + Math.sin(t * 0.84) * text.height * 0.16];
      if (x === null) [x, y] = goal;
      const ease = still ? 1 : 1 - Math.exp(-seconds * 3.2);
      x += (goal[0] - x) * ease;
      y += (goal[1] - y) * ease;
      end.mark = [x, y, size, 1];
    };
  }

  // MARK: - The quiet line, and the commands

  new IntersectionObserver(([entry], observer) => {
    if (!entry.isIntersecting) return;
    entry.target.classList.add('on');
    observer.disconnect();
  }, { threshold: 0.6 }).observe($('.privacy figure'));

  $('.copy').addEventListener('click', async ({ target }) => {
    await navigator.clipboard.writeText($('.code code').textContent);
    target.textContent = 'Copied';
    setTimeout(() => { target.textContent = 'Copy'; }, 1600);
  });
})();
