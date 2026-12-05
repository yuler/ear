/* web/public/main.js - Ear Landing Page Interactivity */

// Chinese is the strict priority/default unless explicitly chosen and saved as "en"
const savedLang = localStorage.getItem("ear_lang");
window.state = Object.assign(window.state || {}, {
  theme: localStorage.getItem("ear_theme") || "dark",
  lang: savedLang === "en" ? "en" : "zh",
  step: 0,
  autoCycle: true,
  currentSentenceIdx: 1,
  revealed: false,
  masked: true,
  isPlaying: false,
  counts: { pass: 14, lag: 3, blind: 2 },
});
const $ = (id) => document.getElementById(id);
window.$ = $;
const state = window.state;

// Static hosting (GitHub Pages): links default to the Releases page and are
// upgraded to direct asset URLs once the GitHub API responds.
const RELEASES_URL = "https://github.com/yuler/ear/releases/latest";
const RELEASE_API = "https://api.github.com/repos/yuler/ear/releases/latest";
const assetUrl = (os) => (state.assets && state.assets[os]) || RELEASES_URL;

const OS_ICONS = {
  mac: '<svg width="18" height="18" fill="currentColor"><use href="/icons.svg#icon-mac"/></svg>',
  windows: '<svg width="18" height="18" fill="currentColor"><use href="/icons.svg#icon-win"/></svg>',
  linux: '<svg width="18" height="18" fill="currentColor"><use href="/icons.svg#icon-linux"/></svg>',
  default: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>',
};

// ── 1. OS Detection for Hero Download Button ──
function initOsDetection() {
  const ua = navigator.userAgent || "";
  const dlBtn = $("hero-dl-btn");
  const dlIcon = $("hero-dl-icon");
  const dlText = $("hero-dl-text");

  if (!dlBtn || !dlText) return;

  if (/Macintosh|Mac OS X/i.test(ua)) {
    dlBtn.href = assetUrl("mac");
    if (dlIcon) dlIcon.innerHTML = OS_ICONS.mac;
    dlText.textContent = state.lang === "en" ? "Download for macOS (Apple Silicon) ↗" : "下载 macOS 版 (Apple Silicon) ↗";
    dlBtn.setAttribute("data-en", "Download for macOS (Apple Silicon) ↗");
  } else if (/Windows/i.test(ua)) {
    dlBtn.href = assetUrl("windows");
    if (dlIcon) dlIcon.innerHTML = OS_ICONS.windows;
    dlText.textContent = state.lang === "en" ? "Download for Windows (64-bit) ↗" : "下载 Windows 版 (64 位) ↗";
    dlBtn.setAttribute("data-en", "Download for Windows (64-bit) ↗");
  } else if (/Linux/i.test(ua) && !/Android/i.test(ua)) {
    dlBtn.href = assetUrl("linux");
    if (dlIcon) dlIcon.innerHTML = OS_ICONS.linux;
    dlText.textContent = state.lang === "en" ? "Download for Linux (x64) ↗" : "下载 Linux 版 (x64) ↗";
    dlBtn.setAttribute("data-en", "Download for Linux (x64) ↗");
  } else {
    dlBtn.href = "#download";
    if (dlIcon) dlIcon.innerHTML = OS_ICONS.default;
    dlText.textContent = state.lang === "en" ? "Get Ear for Desktop ↗" : "获取 Ear 桌面版 ↗";
  }
}

// ── 2. Theme Toggle ──
function setTheme(t) {
  state.theme = t;
  document.documentElement.setAttribute("data-theme", t);
  localStorage.setItem("ear_theme", t);
  const icon = $("theme-icon");
  if (icon) icon.textContent = t === "dark" ? "☀️" : "🌙";
  const btn = $("theme-btn");
  if (btn) btn.setAttribute("title", t === "dark" ? "切换到浅色模式" : "切换到深色模式");
}

function initTheme() {
  setTheme(state.theme);
  const btn = $("theme-btn");
  if (btn) {
    btn.addEventListener("click", () => {
      setTheme(state.theme === "dark" ? "light" : "dark");
    });
  }
}

// ── 3. Language Switcher (Chinese by default if not chosen before) ──
function setLang(l) {
  state.lang = l === "en" ? "en" : "zh";
  localStorage.setItem("ear_lang", state.lang);
  document.documentElement.lang = state.lang === "en" ? "en" : "zh-CN";
  const btn = $("lang-btn");
  if (btn) {
    btn.textContent = state.lang === "en" ? "中文" : "EN";
    btn.title = state.lang === "en" ? "切换为中文 / Switch to Chinese" : "切换为英文 / Switch to English";
  }

  document.querySelectorAll("[data-i18n]").forEach((el) => {
    const key = el.getAttribute("data-i18n");
    if (el.dataset.zh === undefined) el.dataset.zh = el.innerHTML;
    if (state.lang === "en" && typeof I18N !== "undefined" && I18N.en && I18N.en[key]) {
      el.innerHTML = I18N.en[key];
    } else {
      el.innerHTML = el.dataset.zh;
    }
  });

  initOsDetection();
  if (typeof window.updateMockDemoLang === "function") {
    window.updateMockDemoLang(state.lang);
  }
}

function initLang() {
  const saved = localStorage.getItem("ear_lang");
  // Default to Chinese if user hasn't explicitly chosen before
  const initial = saved === "en" ? "en" : "zh";
  if (initial === "en") {
    setLang("en");
  } else {
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      if (el.dataset.zh === undefined) el.dataset.zh = el.innerHTML;
    });
    const btn = $("lang-btn");
    if (btn) {
      btn.textContent = "EN";
      btn.title = "切换为英文 / Switch to English";
    }
  }

  const btn = $("lang-btn");
  if (btn) {
    btn.addEventListener("click", () => {
      setLang(state.lang === "zh" ? "en" : "zh");
    });
  }
}

// ── 4. Web Speech Synthesis TTS ──
function speakText(text, rate = 1.0) {
  if (!("speechSynthesis" in window)) return;
  window.speechSynthesis.cancel();
  const utterance = new SpeechSynthesisUtterance(text);
  utterance.lang = "en-US";
  utterance.rate = rate;
  window.speechSynthesis.speak(utterance);
}

// ── 5. Interactive Desktop App Walkthrough & Video Practice ──
// Sourced from /player-demo.js to keep concerns isolated and file tokens bounded.
// ── 6. Dynamically Sync Latest Release ──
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
    const links = { mac: "dl-mac-link", windows: "dl-win-link", linux: "dl-linux-link" };
    for (const [os, id] of Object.entries(links)) {
      const el = $(id);
      if (el && state.assets[os]) el.href = state.assets[os];
    }
    initOsDetection();
  } catch (err) {
    // Keep Releases page fallback links
  }
}

// ── 7. AI Prompt 1-Click Copy ──
function initAiCopy() {
  const btn = $("btn-copy-prompt");
  const promptEl = $("ai-prompt-text");
  const btnText = $("copy-btn-text");

  if (!btn || !promptEl) return;

  const copy = () => {
    const text = promptEl.textContent.trim();
    const handleCopied = () => {
      btn.classList.add("copied");
      if (btnText) btnText.textContent = state.lang === "en" ? "✓ Copied!" : "✓ 已复制提示词";
      setTimeout(() => {
        btn.classList.remove("copied");
        if (btnText) btnText.textContent = state.lang === "en" ? "Copy Prompt" : "复制提示词";
      }, 2000);
    };

    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(handleCopied).catch(() => {
        fallbackCopy(text, handleCopied);
      });
    } else {
      fallbackCopy(text, handleCopied);
    }
  };

  btn.addEventListener("click", copy);
  promptEl.addEventListener("click", copy);
}

function fallbackCopy(text, cb) {
  const input = document.createElement("textarea");
  input.value = text;
  document.body.appendChild(input);
  input.select();
  document.execCommand("copy");
  document.body.removeChild(input);
  cb();
}

// ── Initializer ──
document.addEventListener("DOMContentLoaded", () => {
  initTheme();
  // Mount the demo first so initLang() also translates its data-i18n labels.
  if (window.initAppMockup) window.initAppMockup();
  initLang();
  initOsDetection();
  initAiCopy();
  syncLatestRelease();
});
