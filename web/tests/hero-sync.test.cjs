const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

function createMockEnv({ reducedMotion = true } = {}) {
  const elements = new Map();
  function el(id) {
    if (!elements.has(id)) {
      const listeners = new Map();
      const classes = new Set();
      elements.set(id, {
        id,
        innerHTML: '',
        textContent: '',
        dataset: {},
        style: {},
        classList: {
          add: (c) => classes.add(c),
          remove: (c) => classes.delete(c),
          contains: (c) => classes.has(c),
          toggle: (c, v) => (v === undefined ? (classes.has(c) ? classes.delete(c) : classes.add(c)) : v ? classes.add(c) : classes.delete(c)),
        },
        addEventListener(type, fn) {
          listeners.set(type, fn);
        },
        click() {
          listeners.get('click')?.({ target: { closest: () => null }, currentTarget: {} });
        },
        emit(type) {
          listeners.get(type)?.();
        },
      });
    }
    return elements.get(id);
  }

  const video = el('hero-video');
  video.duration = 10;
  video.currentTime = 0;
  video.play = () => Promise.resolve();
  video.pause = () => {};

  const ids = [
    'desk-stream', 'ios-stream', 'desk-words', 'hero-blocker', 'hero-blocker-caption',
    'ios-blocker', 'ios-blocker-text', 'ios-inspector-body', 'desk-range', 'desk-diff',
    'desk-counter', 'desk-hairline', 'desk-eye', 'hero-mask-btn', 'ios-dock-mask',
    'ios-range', 'ios-counter', 'hero-seek-fill', 'hero-seek-knob', 'ios-progress-fill',
    'hero-time', 'hero-play', 'ios-dock-play', 'hero-prev', 'hero-next', 'hero-repeat',
    'desk-repeat', 'hero-seek',
  ];
  ids.forEach(el);

  const ctx = {
    document: {
      documentElement: { lang: 'zh-CN' },
      getElementById: (id) => elements.get(id) || null,
    },
    window: {
      matchMedia: () => ({ matches: reducedMotion }),
    },
    setInterval: () => 1,
    clearInterval: () => {},
  };
  ctx.window.document = ctx.document;
  vm.createContext(ctx);
  const src = fs.readFileSync(path.join(__dirname, '../public/hero-sync.js'), 'utf8');
  vm.runInContext(src, ctx);
  return { ctx, el, video };
}

test('hero-sync renders masked streams and syncs desktop + iPhone on click reveal', () => {
  const { ctx, el } = createMockEnv({ reducedMotion: true });
  ctx.window.initHeroSync();

  assert.match(el('desk-stream').innerHTML, /s-row active masked/);
  assert.match(el('ios-stream').innerHTML, /ios-row active/);
  assert.equal(el('hero-blocker').classList.contains('revealed'), false);
  assert.equal(el('ios-blocker').classList.contains('revealed'), false);

  // Click blocker to reveal current sentence on both Desktop and iPhone
  el('hero-blocker').click();
  assert.equal(el('hero-blocker').classList.contains('revealed'), true);
  assert.equal(el('ios-blocker').classList.contains('revealed'), true);
  assert.match(el('ios-inspector-body').innerHTML, /My second story/);
});

test('hero-sync advances sentence when video timeupdate fires', () => {
  const { ctx, el, video } = createMockEnv({ reducedMotion: true });
  ctx.window.initHeroSync();

  video.currentTime = 4.5;
  video.emit('timeupdate');

  assert.equal(el('desk-counter').textContent, '2/3 · 152 wpm');
  assert.equal(el('ios-counter').textContent, '2/3');
  assert.equal(el('hero-seek-fill').style.width, '45%');
  assert.equal(el('ios-progress-fill').style.width, '45%');
});

test('i18n covers every data-i18n key in index.html and features-ui.js', () => {
  const html = fs.readFileSync(path.join(__dirname, '../public/index.html'), 'utf8')
    + fs.readFileSync(path.join(__dirname, '../public/features-ui.js'), 'utf8');
  const i18nSrc = fs.readFileSync(path.join(__dirname, '../public/i18n.js'), 'utf8');
  const ctx = { window: {} };
  vm.createContext(ctx);
  vm.runInContext(i18nSrc, ctx);

  const keys = [...html.matchAll(/data-i18n="([^"]+)"/g)].map((m) => m[1]);
  assert.ok(keys.length > 20, 'expected data-i18n keys in index.html');
  for (const key of keys) {
    assert.ok(ctx.window.I18N.en[key], `missing English translation for data-i18n="${key}"`);
  }
});
