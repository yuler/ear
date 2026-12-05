/* web/public/main.js — i18n, OS-aware CTA, Releases API (dark-only theme) */

const RELEASES_URL = "https://github.com/yuler/ear/releases/latest";
const RELEASE_API = "https://api.github.com/repos/yuler/ear/releases/latest";

const $ = (id) => document.getElementById(id);

const savedLang = localStorage.getItem("ear_lang");
const state = {
  lang: savedLang === "en" ? "en" : "zh",
  assets: null,
};

const icon = (id) => `<svg class="i"><use href="/icons.svg#${id}"/></svg>`;
const OS_ICONS = { mac: icon("icon-mac"), windows: icon("icon-win"), linux: icon("icon-linux") };

function assetUrl(os) {
  return (state.assets && state.assets[os]) || RELEASES_URL;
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
  window.initFeaturesUI?.();
  window.initDecor?.();
  window.initHeroSync?.();
  initLang();
  initOsDetection();
  syncLatestRelease();
});
