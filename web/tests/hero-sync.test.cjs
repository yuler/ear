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
        querySelectorAll: () => [],
        setAttribute() {},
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
  video.paused = false;
  video.play = () => Promise.resolve();
  video.pause = () => {};

  const iosVideo = el('ios-video');
  iosVideo.duration = 10;
  iosVideo.currentTime = 0;
  iosVideo.paused = false;
  iosVideo.play = () => Promise.resolve();
  iosVideo.pause = () => {};

  const ids = [
    'hero-stage', 'story-tabs', 'desk-stream', 'ios-stream', 'desk-words',
    'hero-blocker', 'hero-blocker-caption', 'ios-blocker', 'ios-blocker-text',
    'ios-inspector-body', 'desk-range', 'desk-diff', 'desk-counter', 'desk-hairline',
    'desk-eye', 'hero-mask-btn', 'ios-dock-mask', 'ios-range', 'ios-counter',
    'hero-seek-fill', 'hero-seek-knob', 'ios-progress-fill', 'hero-time',
    'hero-play', 'ios-dock-play', 'hero-prev', 'hero-next', 'hero-repeat',
    'desk-repeat', 'hero-seek', 'dl-video-bar', 'dl-sub-bar', 'dl-video-pct',
    'dl-sub-pct', 'dl-status-pill', 'sheet-status', 'mac-sync-label', 'mac-sync-pct',
    'mac-sync-bar', 'lan-badge-text', 'ios-net', 'ios-mirror-badge', 'ios-mirror-src',
    'ios-sync-pct', 'ios-sync-bar',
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
  };
  ctx.window.document = ctx.document;
  vm.createContext(ctx);
  const src = fs.readFileSync(path.join(__dirname, '../public/hero-sync.js'), 'utf8');
  vm.runInContext(src, ctx);
  return { ctx, el, video, iosVideo };
}

test('hero-sync renders masked streams and syncs desktop + iPhone on click reveal', () => {
  const { ctx, el } = createMockEnv({ reducedMotion: true });
  ctx.window.initHeroSync();

  assert.match(el('desk-stream').innerHTML, /s-row active masked/);
  assert.match(el('ios-stream').innerHTML, /ios-row active/);
  assert.equal(el('hero-blocker').classList.contains('revealed'), false);
  assert.equal(el('ios-blocker').classList.contains('revealed'), false);

  el('hero-blocker').click();
  assert.equal(el('hero-blocker').classList.contains('revealed'), true);
  assert.equal(el('ios-blocker').classList.contains('revealed'), true);
  assert.match(el('ios-inspector-body').innerHTML, /lawyer and his wife/);
});

test('hero-sync transitions across 5 acts and seeks smoothly with scaleX', () => {
  const { ctx, el } = createMockEnv({ reducedMotion: true });
  ctx.window.initHeroSync();

  assert.equal(el('hero-stage').dataset.act, '1');

  ctx.window.setHeroAct(3);
  assert.equal(el('hero-stage').dataset.act, '3');
  assert.equal(el('sheet-status').textContent, '等待扫码');

  ctx.window.setHeroAct(4);
  assert.equal(el('hero-stage').dataset.act, '4');
  assert.equal(el('lan-badge-text').textContent, '24 MB/s');

  ctx.window.setHeroAct(5);
  assert.equal(el('hero-stage').dataset.act, '5');
  assert.equal(el('ios-mirror-badge').textContent, '离线就绪');

  ctx.window.seekHeroDemo(4.5);
  assert.equal(el('desk-counter').textContent, '2/3 · 152 wpm');
  assert.equal(el('ios-counter').textContent, '2/3');
  assert.equal(el('hero-seek-fill').style.transform, 'scaleX(0.4500)');
  assert.equal(el('ios-progress-fill').style.transform, 'scaleX(0.4500)');
});

test('i18n covers every data-i18n key in index.html and hero-stage-ui.js', () => {
  const html = fs.readFileSync(path.join(__dirname, '../public/index.html'), 'utf8')
    + fs.readFileSync(path.join(__dirname, '../public/hero-stage-ui.js'), 'utf8');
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
