/* web/public/main.js — theme, i18n, OS-aware CTA, Releases API */

const RELEASES_URL = "https://github.com/yuler/ear/releases/latest";
const RELEASE_API = "https://api.github.com/repos/yuler/ear/releases/latest";
const RELEASES_LIST_API = "https://api.github.com/repos/yuler/ear/releases?per_page=20";
const MACOS_NATIVE_VERSION_URL = "/releases/macos/version.json";
const MACOS_NATIVE_FALLBACK = {
  version: "v0.0.1",
  url: "https://github.com/yuler/ear/releases/download/macos-v0.0.1/Ear-macos-arm64.zip",
};

const $ = (id) => document.getElementById(id);

const savedLang = localStorage.getItem("ear_lang");
const savedTheme = localStorage.getItem("ear_theme");
const systemLight = () => window.matchMedia?.("(prefers-color-scheme: light)").matches;
const state = {
  lang: savedLang === "en" ? "en" : "zh",
  theme: savedTheme === "light" || savedTheme === "dark" ? savedTheme : (systemLight() ? "light" : "dark"),
  assets: null,
  macosNative: { ...MACOS_NATIVE_FALLBACK },
};

// ── 1. Theme Switcher (follows system by default, persisted in localStorage) ──
function applyTheme(theme, persist = false) {
  state.theme = theme === "light" ? "light" : "dark";
  if (persist) localStorage.setItem("ear_theme", state.theme);
  document.documentElement.dataset.theme = state.theme;
  const meta = $("theme-color-meta");
  if (meta) meta.setAttribute("content", state.theme === "light" ? "#ffffff" : "#0a0a0a");
  const iconUse = $("theme-icon");
  if (iconUse) iconUse.setAttribute("href", state.theme === "light" ? "/icons.svg#i-moon" : "/icons.svg#i-sun");
}

function initTheme() {
  applyTheme(state.theme, false);
  $("theme-btn")?.addEventListener("click", () => {
    applyTheme(state.theme === "dark" ? "light" : "dark", true);
  });
  window.matchMedia?.("(prefers-color-scheme: light)").addEventListener?.("change", (e) => {
    if (!localStorage.getItem("ear_theme")) applyTheme(e.matches ? "light" : "dark", false);
  });
}

const TESTFLIGHT_URL = "https://testflight.apple.com/join/qCAcBV77";
const icon = (id) => `<svg class="i"><use href="/icons.svg#${id}"/></svg>`;
const OS_ICONS = {
  mac: icon("icon-mac"),
  windows: icon("icon-win"),
  linux: icon("icon-linux"),
  ios: icon("i-phone"),
};

function assetUrl(os) {
  return (state.assets && state.assets[os]) || RELEASES_URL;
}

// ── 2. OS Detection for Hero Download Button ──
function initOsDetection() {
  const ua = navigator.userAgent || "";
  const dlBtn = $("hero-dl-btn");
  const dlIcon = $("hero-dl-icon");
  const dlText = $("hero-dl-text");
  const ctaLinks = $("hero-cta-links");
  if (!dlBtn || !dlText) return;

  const en = state.lang === "en";
  const isIOS = /iPhone|iPad|iPod/i.test(ua);

  if (isIOS) {
    dlBtn.href = TESTFLIGHT_URL;
    dlBtn.target = "_blank";
    dlBtn.rel = "noopener noreferrer";
    if (dlIcon) dlIcon.innerHTML = OS_ICONS.ios;
    dlText.textContent = en ? "Download for iPhone (TestFlight)" : "下载 iPhone 版 (TestFlight)";
    if (ctaLinks) {
      ctaLinks.innerHTML = `<a href="#download">${en ? "Desktop downloads" : "桌面端下载"}</a>`;
    }
    return;
  }

  dlBtn.removeAttribute("target");
  dlBtn.removeAttribute("rel");
  if (/Windows/i.test(ua)) {
    dlBtn.href = assetUrl("windows");
    if (dlIcon) dlIcon.innerHTML = OS_ICONS.windows;
    dlText.textContent = en ? "Download for Windows" : "下载 Windows 版";
  } else if (/Linux/i.test(ua) && !/Android/i.test(ua)) {
    dlBtn.href = assetUrl("linux");
    if (dlIcon) dlIcon.innerHTML = OS_ICONS.linux;
    dlText.textContent = en ? "Download for Linux" : "下载 Linux 版";
  } else {
    dlBtn.href = assetUrl("mac");
    if (dlIcon) dlIcon.innerHTML = OS_ICONS.mac;
    dlText.textContent = en ? "Download for macOS" : "下载 macOS 版";
  }

  if (ctaLinks) {
    const { url: nativeUrl, version: nativeVersion } = state.macosNative;
    const iosLabel = en ? "iPhone (TestFlight)" : "iPhone 版 (TestFlight)";
    const otherLabel = en ? "Other platforms" : "其他平台";
    ctaLinks.innerHTML =
      `<a id="hero-mac-native-link" href="${nativeUrl}">macOS Native · ${nativeVersion}</a>` +
      `<span class="cta-dot" aria-hidden="true">·</span>` +
      `<a href="${TESTFLIGHT_URL}" target="_blank" rel="noopener noreferrer">${iosLabel}</a>` +
      `<span class="cta-dot" aria-hidden="true">·</span>` +
      `<a href="#download">${otherLabel}</a>`;
  }
}

// ── 3. Language Switcher (Chinese default) ──
function setLang(lang) {
  state.lang = lang === "en" ? "en" : "zh";
  localStorage.setItem("ear_lang", state.lang);
  document.documentElement.lang = state.lang === "en" ? "en" : "zh-CN";
  const label = $("lang-label");
  if (label) label.textContent = state.lang === "en" ? "中文" : "EN";

  document.querySelectorAll("[data-i18n]").forEach((el) => {
    const key = el.getAttribute("data-i18n");
    if (el.dataset.zh === undefined) el.dataset.zh = el.innerHTML;
    if (state.lang === "en" && window.I18N?.en?.[key]) {
      el.innerHTML = window.I18N.en[key];
    } else {
      el.innerHTML = el.dataset.zh;
    }
  });

  initOsDetection();
  window.refreshHeroSyncLang?.();
  window.refreshStatementLang?.();
}

function initLang() {
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    if (el.dataset.zh === undefined) el.dataset.zh = el.innerHTML;
  });
  if (state.lang === "en") setLang("en");
  $("lang-btn")?.addEventListener("click", () => {
    setLang(state.lang === "zh" ? "en" : "zh");
  });
}

// ── 4. Upgrade download links to direct GitHub Release assets ──
function pickAssets(release) {
  const assets = {};
  for (const { name = "", browser_download_url: url } of release.assets || []) {
    if (/ear-extension-chrome.*\.zip$/i.test(name)) assets.extChrome = url;
    else if (/ear-extension-firefox.*\.zip$/i.test(name)) assets.extFirefox = url;
    else if (/macos.*\.zip$/i.test(name) || /\.dmg$/i.test(name)) assets.mac = url;
    else if (/windows.*\.zip$/i.test(name) || /\.exe$/i.test(name)) assets.windows = url;
    else if (/linux.*\.tar\.gz$/i.test(name) || /\.AppImage$/i.test(name)) assets.linux = url;
  }
  return assets;
}

function readMacosNativeFromDom() {
  const link = $("dl-mac-native-link");
  const meta = $("dl-mac-native-meta");
  const versionMatch = String((meta && meta.textContent) || "").match(/v\d+\.\d+\.\d+/);
  if (link && link.href && versionMatch) {
    return { version: versionMatch[0], url: link.href };
  }
  return null;
}

function applyMacosNative() {
  const { version, url } = state.macosNative;
  const link = $("dl-mac-native-link");
  if (link) link.href = url;
  const meta = $("dl-mac-native-meta");
  if (meta) meta.textContent = `${version} · Apple Silicon`;
}

function seedMacosNativeFromDom() {
  const native = readMacosNativeFromDom();
  if (native) state.macosNative = native;
}

async function syncLatestRelease() {
  seedMacosNativeFromDom();
  const headers = { Accept: "application/vnd.github+json" };
  const [latestRes, listRes, nativeRes] = await Promise.allSettled([
    fetch(RELEASE_API, { headers }).then((r) => (r.ok ? r.json() : null)),
    fetch(RELEASES_LIST_API, { headers }).then((r) => (r.ok ? r.json() : null)),
    fetch(MACOS_NATIVE_VERSION_URL).then((r) => (r.ok ? r.json() : null)),
  ]);

  if (latestRes.status === "fulfilled" && latestRes.value) {
    const release = latestRes.value;
    const versionEl = $("hero-version");
    if (versionEl && release.tag_name) {
      versionEl.textContent = release.tag_name;
      versionEl.hidden = false;
    }
    state.assets = pickAssets(release);
    // Per-product releases: extension zips live on the rolling extension-latest
    // release, or on the legacy monolithic v* latest release before the first
    // extension-v* release. Prefer extension-latest when it exists.
    if (listRes.status === "fulfilled" && Array.isArray(listRes.value)) {
      const ext = listRes.value.find((r) => r && !r.draft && r.tag_name === "extension-latest");
      if (ext) {
        const extAssets = pickAssets(ext);
        if (extAssets.extChrome) state.assets.extChrome = extAssets.extChrome;
        if (extAssets.extFirefox) state.assets.extFirefox = extAssets.extFirefox;
      }
    }
    const map = {
      mac: "dl-mac-link",
      windows: "dl-win-link",
      linux: "dl-linux-link",
      extChrome: "dl-ext-chrome-link",
      extFirefox: "dl-ext-firefox-link",
    };
    for (const [os, id] of Object.entries(map)) {
      const el = $(id);
      if (el && state.assets[os]) el.href = state.assets[os];
    }
  }

  if (nativeRes.status === "fulfilled" && nativeRes.value) {
    const native = nativeRes.value;
    if (native.version && native.url) {
      state.macosNative = { version: native.version, url: native.url };
      applyMacosNative();
    }
  }

  initOsDetection();
}

document.addEventListener("DOMContentLoaded", () => {
  initTheme();
  window.initHeroStageUI?.();
  window.initDecor?.();
  window.initHeroSync?.();
  seedMacosNativeFromDom();
  initLang();
  initOsDetection();
  syncLatestRelease();
});
