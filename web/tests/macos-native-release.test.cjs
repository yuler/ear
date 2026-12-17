const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

function loadMain({ fetchImpl, userAgent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)' } = {}) {
  const elements = new Map();
  function el(id) {
    if (!elements.has(id)) {
      elements.set(id, {
        id,
        href: '',
        innerHTML: '',
        textContent: '',
        hidden: true,
        dataset: {},
        setAttribute() {},
        removeAttribute() {},
        addEventListener() {},
      });
    }
    return elements.get(id);
  }

  for (const id of [
    'hero-dl-btn', 'hero-dl-icon', 'hero-dl-text', 'hero-version', 'hero-cta-links',
    'dl-mac-link', 'dl-win-link', 'dl-linux-link', 'dl-ext-chrome-link', 'dl-ext-firefox-link',
    'dl-mac-native-link', 'dl-mac-native-meta',
  ]) {
    el(id);
  }

  let domReady;
  const ctx = {
    console,
    Promise,
    localStorage: { getItem: () => null, setItem() {} },
    navigator: { userAgent },
    fetch: fetchImpl,
    document: {
      documentElement: { dataset: {}, lang: 'zh-CN' },
      getElementById: (id) => elements.get(id) || null,
      querySelectorAll: () => [],
      addEventListener: (event, fn) => {
        if (event === 'DOMContentLoaded') domReady = fn;
      },
    },
    window: {
      matchMedia: () => ({ matches: false, addEventListener() {} }),
    },
  };
  ctx.globalThis = ctx;

  const code = fs.readFileSync(path.join(__dirname, '..', 'public', 'main.js'), 'utf8');
  vm.runInNewContext(code, ctx, { filename: 'main.js' });
  return { ctx, elements, domReady };
}

test('pickMacosNativeRelease picks latest non-draft macos-v* release and ignores appcast/desktop tags', () => {
  const { ctx } = loadMain({ fetchImpl: async () => ({ ok: false }) });

  const picked = ctx.pickMacosNativeRelease([
    { tag_name: 'macos-appcast', draft: false, assets: [{ name: 'appcast.xml', browser_download_url: 'https://example.com/appcast.xml' }] },
    { tag_name: 'v0.0.124', draft: false, assets: [{ name: 'Ear-0.0.124-macos-aarch64.zip', browser_download_url: 'https://example.com/desktop.zip' }] },
    { tag_name: 'macos-v0.0.3', draft: true, assets: [{ name: 'Ear-macos-arm64.zip', browser_download_url: 'https://example.com/draft.zip' }] },
    { tag_name: 'macos-v0.0.2', draft: false, assets: [{ name: 'Ear-macos-arm64.zip', browser_download_url: 'https://example.com/native-0.0.2.zip' }] },
    { tag_name: 'macos-v0.0.1', draft: false, assets: [{ name: 'Ear-macos-arm64.zip', browser_download_url: 'https://example.com/native-0.0.1.zip' }] },
  ]);

  assert.deepEqual({ ...picked }, {
    version: 'v0.0.2',
    url: 'https://example.com/native-0.0.2.zip',
  });
});

test('syncLatestRelease updates macOS Native download link, version meta, and Hero CTA link', async () => {
  const { ctx, elements } = loadMain({
    fetchImpl: async (url) => {
      if (url.endsWith('/releases/latest')) {
        return {
          ok: true,
          json: async () => ({
            tag_name: 'v0.0.124',
            assets: [
              { name: 'Ear-0.0.124-macos-aarch64.zip', browser_download_url: 'https://example.com/desktop-mac.zip' },
            ],
          }),
        };
      }
      return {
        ok: true,
        json: async () => ([
          {
            tag_name: 'macos-v0.0.2',
            draft: false,
            assets: [
              { name: 'appcast.xml', browser_download_url: 'https://example.com/appcast.xml' },
              { name: 'Ear-macos-arm64.zip', browser_download_url: 'https://example.com/Ear-macos-arm64-0.0.2.zip' },
            ],
          },
        ]),
      };
    },
  });

  await ctx.syncLatestRelease();

  assert.equal(elements.get('dl-mac-link').href, 'https://example.com/desktop-mac.zip');
  assert.equal(elements.get('dl-mac-native-link').href, 'https://example.com/Ear-macos-arm64-0.0.2.zip');
  assert.equal(elements.get('dl-mac-native-meta').textContent, 'v0.0.2 · Apple Silicon');
  assert.match(elements.get('hero-cta-links').innerHTML, /href="https:\/\/example\.com\/Ear-macos-arm64-0\.0\.2\.zip"/);
  assert.match(elements.get('hero-cta-links').innerHTML, /macOS Native · v0\.0\.2/);
});

test('syncLatestRelease keeps fallback macOS Native link and version when releases API fails', async () => {
  const { ctx, elements } = loadMain({
    fetchImpl: async () => {
      throw new Error('rate limited');
    },
  });

  await ctx.syncLatestRelease();

  assert.match(
    elements.get('hero-cta-links').innerHTML,
    /href="https:\/\/github\.com\/yuler\/ear\/releases\/download\/macos-v0\.0\.1\/Ear-macos-arm64\.zip"/
  );
  assert.match(elements.get('hero-cta-links').innerHTML, /macOS Native · v0\.0\.1/);
});

test('syncLatestRelease points extension download links at extension-latest when it exists', async () => {
  const { ctx, elements } = loadMain({
    fetchImpl: async (url) => {
      if (url.endsWith('/releases/latest')) {
        return {
          ok: true,
          json: async () => ({
            tag_name: 'desktop-v0.1.0',
            assets: [
              { name: 'Ear-0.1.0-linux-x86_64.tar.gz', browser_download_url: 'https://example.com/desktop-linux.tar.gz' },
            ],
          }),
        };
      }
      return {
        ok: true,
        json: async () => ([
          { tag_name: 'desktop-v0.1.0', draft: false, assets: [] },
          {
            tag_name: 'extension-latest',
            draft: false,
            assets: [
              { name: 'ear-extension-chrome.zip', browser_download_url: 'https://example.com/ext-chrome.zip' },
              { name: 'ear-extension-firefox.zip', browser_download_url: 'https://example.com/ext-firefox.zip' },
            ],
          },
        ]),
      };
    },
  });

  await ctx.syncLatestRelease();

  assert.equal(elements.get('dl-linux-link').href, 'https://example.com/desktop-linux.tar.gz');
  assert.equal(elements.get('dl-ext-chrome-link').href, 'https://example.com/ext-chrome.zip');
  assert.equal(elements.get('dl-ext-firefox-link').href, 'https://example.com/ext-firefox.zip');
});

test('syncLatestRelease keeps legacy latest extension links before extension-latest exists', async () => {
  const { ctx, elements } = loadMain({
    fetchImpl: async (url) => {
      if (url.endsWith('/releases/latest')) {
        return {
          ok: true,
          json: async () => ({
            tag_name: 'v0.0.124',
            assets: [
              { name: 'ear-extension-chrome.zip', browser_download_url: 'https://example.com/legacy-chrome.zip' },
            ],
          }),
        };
      }
      return { ok: true, json: async () => ([{ tag_name: 'v0.0.124', draft: false, assets: [] }]) };
    },
  });

  await ctx.syncLatestRelease();

  assert.equal(elements.get('dl-ext-chrome-link').href, 'https://example.com/legacy-chrome.zip');
});
