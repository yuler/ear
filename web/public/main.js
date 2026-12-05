/* web/public/main.js — Theme (system default + toggle), i18n, OS CTA, Releases API */

const RELEASES_URL = "https://github.com/yuler/ear/releases/latest";
const RELEASE_API = "https://api.github.com/repos/yuler/ear/releases/latest";

const $ = (id) => document.getElementById(id);

const savedLang = localStorage.getItem("ear_lang");
const state = {
  lang: savedLang === "en" ? "en" : "zh",
  theme: null,
  assets: null,
};

const OS_ICONS = {
  mac: '<svg width="16" height="16" fill="currentColor"><use href="/icons.svg#icon-mac"/></svg>',
  windows: '<svg width="16" height="16" fill="currentColor"><use href="/icons.svg#icon-win"/></svg>',
  linux: '<svg width="16" height="16" fill="currentColor"><use href="/icons.svg#icon-linux"/></svg>',
};

function assetUrl(os) {
  return (state.assets && state.assets[os]) || RELEASES_URL;
}

// ── 1. Theme (follows system by default, persists manual override) ──
function resolveInitialTheme() {
  const saved = localStorage.getItem("ear_theme");
  if (saved === "light" || saved === "dark") return saved;
  return window.matchMedia?.("(prefers-color-scheme: dark)")?.matches ? "dark" : "light";
}

function applyTheme(theme, persist) {
  state.theme = theme;
  document.documentElement.setAttribute("data-theme", theme);
  if (persist) localStorage.setItem("ear_theme", theme);
  const icon = $("theme-icon");
  if (icon) icon.textContent = theme === "dark" ? "☀" : "☾";
}

function initTheme() {
  applyTheme(resolveInitialTheme(), false);
  $("theme-btn")?.addEventListener("click", () => {
    applyTheme(state.theme === "dark" ? "light" : "dark", true);
  });
  window.matchMedia?.("(prefers-color-scheme: dark)")?.addEventListener?.("change", (e) => {
    if (!localStorage.getItem("ear_theme")) {
      applyTheme(e.matches ? "dark" : "light", false);
    }
  });
}

// ── 2. OS Detection for Hero Download Button ──
function initOsDetection() {
  const ua = navigator.userAgent || "";
  const dlBtn = $("hero-dl-btn");
  const dlIcon = $("hero-dl-icon");
  const dlText = $("hero-dl-text");
  if (!dlBtn || !dlText) return;

  const en = state.lang === "en";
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
}

// ── 3. Language Switcher (Chinese default) ──
function setLang(lang) {
  state.lang = lang === "en" ? "en" : "zh";
  localStorage.setItem("ear_lang", state.lang);
  document.documentElement.lang = state.lang === "en" ? "en" : "zh-CN";
  const btn = $("lang-btn");
  if (btn) btn.textContent = state.lang === "en" ? "中文" : "EN";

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
    if (/macos.*\.zip$/i.test(name) || /\.dmg$/i.test(name)) assets.mac = url;
    else if (/windows.*\.zip$/i.test(name) || /\.exe$/i.test(name)) assets.windows = url;
    else if (/linux.*\.tar\.gz$/i.test(name) || /\.AppImage$/i.test(name)) assets.linux = url;
  }
  return assets;
}

async function syncLatestRelease() {
  try {
    const res = await fetch(RELEASE_API, { headers: { Accept: "application/vnd.github+json" } });
    if (!res.ok) return;
    state.assets = pickAssets(await res.json());
    const map = { mac: "dl-mac-link", windows: "dl-win-link", linux: "dl-linux-link" };
    for (const [os, id] of Object.entries(map)) {
      const el = $(id);
      if (el && state.assets[os]) el.href = state.assets[os];
    }
    initOsDetection();
  } catch (_) {
    // Keep GitHub Releases page fallback
  }
}

document.addEventListener("DOMContentLoaded", () => {
  initTheme();
  window.initFeaturesUI?.();
  window.initHeroSync?.();
  initLang();
  initOsDetection();
  syncLatestRelease();
});
