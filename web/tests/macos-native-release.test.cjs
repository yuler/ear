const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

const STAMPED_NATIVE = {
  version: 'v0.0.2',
  url: 'https://github.com/yuler/ear/releases/download/macos-v0.0.2/Ear-macos-arm64.zip',
};

function loadMain({
  fetchImpl,
  userAgent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)',
  native = STAMPED_NATIVE,
} = {}) {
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
    'hero-mac-native-link',
    'dl-mac-link', 'dl-win-link', 'dl-linux-link', 'dl-ext-chrome-link', 'dl-ext-firefox-link',
    'dl-mac-native-link', 'dl-mac-native-meta',
  ]) {
    el(id);
  }

  el('dl-mac-native-link').href = native.url;
  el('dl-mac-native-meta').textContent = `${native.version} · Apple Silicon`;
  el('hero-mac-native-link').href = native.url;
  el('hero-mac-native-link').textContent = `macOS Native · ${native.version}`;
  el('hero-cta-links').innerHTML =
    `<a id="hero-mac-native-link" href="${native.url}">macOS Native · ${native.version}</a>`;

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

function desktopAndListFetch({ versionJson, list = [] } = {}) {
  return async (url) => {
    if (String(url).includes('/releases/macos/version.json')) {
      if (!versionJson) return { ok: false };
      return { ok: true, json: async () => versionJson };
    }
    if (String(url).endsWith('/releases/latest')) {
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
    return { ok: true, json: async () => list };
  };
}

test('syncLatestRelease stamps macOS Native version and download URL from Pages version.json', async () => {
  const { ctx, elements } = loadMain({
    native: {
      version: 'v0.0.1',
      url: 'https://github.com/yuler/ear/releases/download/macos-v0.0.1/Ear-macos-arm64.zip',
    },
    fetchImpl: desktopAndListFetch({
      versionJson: {
        tag: 'macos-v0.0.2',
        version: 'v0.0.2',
        url: 'https://github.com/yuler/ear/releases/download/macos-v0.0.2/Ear-macos-arm64.zip',
      },
      list: [
        {
          tag_name: 'macos-v0.0.9',
          draft: false,
          assets: [
            { name: 'Ear-macos-arm64.zip', browser_download_url: 'https://example.com/should-not-use.zip' },
          ],
        },
      ],
    }),
  });

  await ctx.syncLatestRelease();

  assert.equal(elements.get('dl-mac-link').href, 'https://example.com/desktop-mac.zip');
  assert.equal(
    elements.get('dl-mac-native-link').href,
    'https://github.com/yuler/ear/releases/download/macos-v0.0.2/Ear-macos-arm64.zip'
  );
  assert.equal(elements.get('dl-mac-native-meta').textContent, 'v0.0.2 · Apple Silicon');
  assert.match(
    elements.get('hero-cta-links').innerHTML,
    /href="https:\/\/github\.com\/yuler\/ear\/releases\/download\/macos-v0\.0\.2\/Ear-macos-arm64\.zip"/
  );
  assert.match(elements.get('hero-cta-links').innerHTML, /macOS Native · v0\.0\.2/);
});

test('syncLatestRelease keeps Pages-stamped macOS Native HTML when version.json is missing', async () => {
  const { ctx, elements } = loadMain({
    fetchImpl: async (url) => {
      if (String(url).includes('/releases/macos/version.json')) {
        throw new Error('missing version.json');
      }
      throw new Error('rate limited');
    },
  });

  await ctx.syncLatestRelease();

  assert.equal(elements.get('dl-mac-native-link').href, STAMPED_NATIVE.url);
  assert.equal(elements.get('dl-mac-native-meta').textContent, 'v0.0.2 · Apple Silicon');
  assert.match(elements.get('hero-cta-links').innerHTML, /macOS Native · v0\.0\.2/);
  assert.doesNotMatch(elements.get('hero-cta-links').innerHTML, /v0\.0\.1/);
});

test('syncLatestRelease points extension download links at extension-latest when it exists', async () => {
  const { ctx, elements } = loadMain({
    fetchImpl: async (url) => {
      if (String(url).includes('/releases/macos/version.json')) {
        return { ok: true, json: async () => STAMPED_NATIVE };
      }
      if (String(url).endsWith('/releases/latest')) {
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
      if (String(url).includes('/releases/macos/version.json')) {
        return { ok: true, json: async () => STAMPED_NATIVE };
      }
      if (String(url).endsWith('/releases/latest')) {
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
