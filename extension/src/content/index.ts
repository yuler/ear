import { ext } from "../shared/browser";
import { getDefaults, saveDefaults } from "../shared/defaults";
import {
  captionTrackId,
  extractYouTubeVideoId,
  formatSpeed,
  isWatchOrLiveUrl,
  type DownloadState,
  type ParsedVideo,
} from "../shared/protocol";
import { CHEVRON_DOWN_SVG, CHEVRON_UP_SVG, EAR_LOGO_SVG, renderPopover, type PopoverModel } from "./popover";
import { createPopoverHost } from "./popoverHost";
import { CONTENT_STYLES } from "./styles";

const HOST_ID = "ear-yt-player-control";
const LOCK_CLASS = "ear-keep-controls-visible";

let mountEl: HTMLElement | null = null;
let shadowRoot: ShadowRoot | null = null;
let splitEl: HTMLElement | null = null;
let progFillEl: HTMLElement | null = null;
let mainBtnEl: HTMLButtonElement | null = null;
let arrowBtnEl: HTMLButtonElement | null = null;
const popHost = createPopoverHost();
const popEl = popHost.popEl;

let currentVideoId: string | null = null;
let popoverOpen = false;
let cliConnected = true;
let cliIsDev = false;
let parsing = false;
const extIsDev = (ext.runtime.getManifest?.()?.version || "0.0.0") === "0.0.0";
let parsedVideo: ParsedVideo | null = null;
let parseError: string | null = null;
let selectedQuality = "720p";
let selectedTrack: string | null = null;
let rememberDefault = true;
let downloadState: DownloadState | null = null;

function ensureLockStyle() {
  if (document.getElementById("ear-lock-controls-style")) return;
  const style = document.createElement("style");
  style.id = "ear-lock-controls-style";
  style.textContent = `
    .${LOCK_CLASS} .ytp-chrome-bottom,
    .${LOCK_CLASS} .ytp-gradient-bottom {
      opacity: 1 !important;
      display: block !important;
      pointer-events: auto !important;
    }
    /* Popover open: the progress bar must not catch presses or pop its seek preview */
    .${LOCK_CLASS} .ytp-progress-bar-container {
      pointer-events: none !important;
    }
    .${LOCK_CLASS} .ytp-tooltip {
      display: none !important;
    }
  `;
  document.head.appendChild(style);
}

function setControlsLocked(locked: boolean) {
  const player = document.querySelector(".html5-video-player");
  if (!player) return;
  if (locked) {
    ensureLockStyle();
    player.classList.add(LOCK_CLASS);
  } else {
    player.classList.remove(LOCK_CLASS);
  }
}

function getPageTitle(): string {
  return (
    document.querySelector("h1.ytd-watch-metadata yt-formatted-string")?.textContent?.trim() ||
    document.title.replace(/ - YouTube$/, "").trim() ||
    currentVideoId ||
    ""
  );
}

function detectYouTubeTheme(): "dark" | "light" {
  const html = document.documentElement;
  if (html.hasAttribute("dark")) return "dark";
  const bg = getComputedStyle(html).getPropertyValue("--yt-spec-base-background").trim().toLowerCase();
  if (bg === "#fff" || bg === "#ffffff" || bg.startsWith("rgb(255")) return "light";
  if (bg.startsWith("#0") || bg.startsWith("#1") || bg.startsWith("#2")) return "dark";
  return window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
}

function syncTheme() {
  if (!mountEl) return;
  const theme = detectYouTubeTheme();
  mountEl.setAttribute("data-theme", theme);
  popHost.setTheme(theme);
}

// Progress ticks every ~150ms. Rewriting a button's innerHTML between mousedown and
// mouseup swaps the pressed node out of the DOM, and the browser then drops the click.
// So button markup is only rewritten when it actually changes.
let mainBtnHtml = "";
let arrowOpen: boolean | null = null;

function setMainButtonContent(labelHtml: string, title: string, withLogo = true) {
  if (!mainBtnEl) return;
  const html = withLogo ? `${EAR_LOGO_SVG}${labelHtml}` : labelHtml;
  if (html !== mainBtnHtml) {
    mainBtnEl.innerHTML = html;
    mainBtnHtml = html;
  }
  mainBtnEl.title = title;
}

function setArrow(open: boolean) {
  if (!arrowBtnEl || arrowOpen === open) return;
  arrowBtnEl.innerHTML = open ? CHEVRON_DOWN_SVG : CHEVRON_UP_SVG;
  arrowOpen = open;
}

function updateSplitButton() {
  if (!splitEl || !mainBtnEl || !arrowBtnEl || !progFillEl) return;

  splitEl.classList.remove("done", "warn", "downloading", "open");
  if (popoverOpen) splitEl.classList.add("open");
  setArrow(popoverOpen);

  if (!cliConnected) {
    splitEl.classList.add("warn");
    progFillEl.style.width = "0%";
    setMainButtonContent(`<span>连接 Ear</span>`, "Ear Native Host 未连接，点击查看配置");
    return;
  }

  if (downloadState?.status === "downloading") {
    splitEl.classList.add("downloading");
    const pct = Math.min(100, Math.max(0, Math.round(downloadState.percent)));
    progFillEl.style.width = `${pct}%`;
    const speed = formatSpeed(downloadState.speedBps);
    setMainButtonContent(
      `<span class="ear-prog-text"><span class="ear-prog-pct"></span><span class="ear-prog-speed"></span></span>`,
      "正在下载到 Ear，点击查看进度",
      false,
    );
    const pctEl = mainBtnEl.querySelector<HTMLElement>(".ear-prog-pct");
    const speedEl = mainBtnEl.querySelector<HTMLElement>(".ear-prog-speed");
    if (pctEl) pctEl.textContent = `${pct}%`;
    if (speedEl) {
      speedEl.textContent = speed;
      speedEl.hidden = !speed;
    }
    return;
  }

  if (downloadState?.status === "done") {
    splitEl.classList.add("done");
    progFillEl.style.width = "0%";
    setMainButtonContent(`<span>✓ 已入库</span>`, "已保存到 Ear 本地库，点击查看详情");
    return;
  }

  progFillEl.style.width = "0%";
  setMainButtonContent(`<span>Ear</span>`, extIsDev ? "一键默认模式下载到 Ear (DEV)" : "一键默认模式下载到 Ear");
}

function updatePopover() {
  if (!currentVideoId) return;
  popEl.hidden = !popoverOpen;
  if (!popoverOpen) return;

  const model: PopoverModel = {
    videoId: currentVideoId,
    pageTitle: getPageTitle(),
    cliConnected,
    cliIsDev,
    extIsDev,
    parsing,
    parsed: parsedVideo,
    parseError,
    selectedQuality,
    selectedTrack,
    rememberDefault,
    download: downloadState,
  };

  popHost.position();
  renderPopover(popEl, model, {
    onSelectQuality: (q) => {
      selectedQuality = q;
      updatePopover();
    },
    onSelectTrack: (t) => {
      selectedTrack = t;
      updatePopover();
    },
    onToggleRemember: (checked) => {
      rememberDefault = checked;
    },
    onDownload: () => {
      void triggerDownload(false);
    },
    onRedownload: () => {
      void triggerDownload(false, true);
    },
    onRetryConnect: () => {
      void checkConnectionAndParse();
    },
    onRefresh: () => {
      void checkConnectionAndParse(true);
    },
  });
}

function setPopoverOpen(open: boolean) {
  popoverOpen = open;
  setControlsLocked(open);
  updateSplitButton();
  updatePopover();
  if (open) {
    void checkConnectionAndParse();
  }
}

async function checkConnectionAndParse(force = false) {
  if (!currentVideoId) return;
  const ping = await ext.runtime.sendMessage({ type: "cli:ping" }).catch(() => ({ connected: false }));
  cliConnected = Boolean(ping?.connected);
  cliIsDev = Boolean(ping?.isDev);
  updateSplitButton();
  updatePopover();
  if (!cliConnected || parsing) return;
  if (!force && parsedVideo?.videoId === currentVideoId) return;

  parsing = true;
  parseError = null;
  if (force) {
    parsedVideo = null;
  }
  updatePopover();

  const res = await ext.runtime
    .sendMessage({ type: "video:parse", url: location.href, videoId: currentVideoId, force })
    .catch(() => ({ ok: false, disconnected: true, error: "Ear Native Host unavailable" }));

  parsing = false;
  if (res?.disconnected) {
    cliConnected = false;
  } else if (res?.ok && res.video) {
    parsedVideo = res.video as ParsedVideo;
    if (!selectedTrack && parsedVideo.captionTracks && parsedVideo.captionTracks.length > 0) {
      const manualEn = parsedVideo.captionTracks.find((t) => t.languageCode.startsWith("en") && t.kind !== "asr");
      const anyEn = parsedVideo.captionTracks.find((t) => t.languageCode.startsWith("en"));
      selectedTrack = captionTrackId(manualEn || anyEn || parsedVideo.captionTracks[0]);
    }
  } else {
    parseError = res?.error || "解析视频信息失败";
  }
  updateSplitButton();
  updatePopover();
}

async function triggerDownload(quickMode: boolean, force = false) {
  if (!currentVideoId) return;
  const ping = await ext.runtime.sendMessage({ type: "cli:ping" }).catch(() => ({ connected: false }));
  if (!ping?.connected) {
    cliConnected = false;
    setPopoverOpen(true);
    return;
  }
  cliConnected = true;

  let quality = selectedQuality;
  let captionTrack = selectedTrack;
  if (quickMode) {
    const defaults = await getDefaults();
    quality = defaults.quality;
    captionTrack = defaults.captionTrack;
  } else if (rememberDefault) {
    await saveDefaults({ quality, captionTrack });
  }

  const res = await ext.runtime
    .sendMessage({
      type: "video:download",
      videoId: currentVideoId,
      title: parsedVideo?.title || getPageTitle(),
      quality,
      captionTrack,
      force,
    })
    .catch(() => ({ ok: false, disconnected: true }));

  if (res?.disconnected) {
    cliConnected = false;
    setPopoverOpen(true);
    return;
  }
  if (res?.state) {
    downloadState = res.state as DownloadState;
  }
  updateSplitButton();
  updatePopover();
}

function createControlMount(): HTMLElement {
  const host = document.createElement("div");
  host.id = HOST_ID;
  shadowRoot = host.attachShadow({ mode: "open" });

  const style = document.createElement("style");
  style.textContent = CONTENT_STYLES;
  shadowRoot.appendChild(style);

  splitEl = document.createElement("div");
  splitEl.className = "ear-split";

  progFillEl = document.createElement("div");
  progFillEl.className = "prog-fill";
  splitEl.appendChild(progFillEl);

  mainBtnEl = document.createElement("button");
  mainBtnEl.className = "ear-main-btn";
  mainBtnEl.title = "一键默认模式下载到 Ear";
  mainBtnHtml = `${EAR_LOGO_SVG}<span>Ear</span>`;
  mainBtnEl.innerHTML = mainBtnHtml;
  mainBtnEl.addEventListener("click", (e) => {
    e.stopPropagation();
    if (downloadState?.status === "downloading" || downloadState?.status === "done") {
      setPopoverOpen(!popoverOpen);
      return;
    }
    void triggerDownload(true);
  });

  arrowBtnEl = document.createElement("button");
  arrowBtnEl.className = "ear-arrow-btn";
  arrowBtnEl.title = "展开画质与字幕选项";
  arrowBtnEl.innerHTML = CHEVRON_UP_SVG;
  arrowOpen = false;
  arrowBtnEl.addEventListener("click", (e) => {
    e.stopPropagation();
    setPopoverOpen(!popoverOpen);
  });

  splitEl.appendChild(mainBtnEl);
  splitEl.appendChild(arrowBtnEl);
  if (extIsDev) {
    const ribbon = document.createElement("span");
    ribbon.className = "ear-dev-ribbon";
    ribbon.textContent = "DEV";
    splitEl.appendChild(ribbon);
  }
  shadowRoot.appendChild(splitEl);

  return host;
}

function mountIntoPlayerControls() {
  if (!isWatchOrLiveUrl(location.href)) {
    mountEl?.remove();
    mountEl = null;
    popHost.detach();
    setControlsLocked(false);
    return;
  }

  const rightControls = document.querySelector(".ytp-right-controls");
  if (!rightControls) return;

  if (!mountEl || !rightControls.contains(mountEl)) {
    document.getElementById(HOST_ID)?.remove();
    mountEl = createControlMount();
    // Append at the very right end (immediately right of Fullscreen button)
    rightControls.appendChild(mountEl);
    syncTheme();
    updateSplitButton();
    updatePopover();
  }

  const player = rightControls.closest<HTMLElement>(".html5-video-player");
  if (player && splitEl) popHost.attach(player, splitEl);
}

async function syncCurrentVideo() {
  const nextId = extractYouTubeVideoId(location.href);
  if (nextId !== currentVideoId) {
    currentVideoId = nextId;
    parsedVideo = null;
    parseError = null;
    parsing = false;
    downloadState = null;
    setPopoverOpen(false);

    const defaults = await getDefaults();
    selectedQuality = defaults.quality;
    selectedTrack = defaults.captionTrack;

    if (currentVideoId) {
      const state = await ext.runtime
        .sendMessage({ type: "video:state", videoId: currentVideoId })
        .catch(() => null);
      if (state) {
        cliIsDev = Boolean(state.cliIsDev);
        if (state.parsed) parsedVideo = state.parsed;
        if (state.download) downloadState = state.download;
      }
    }
  }
  mountIntoPlayerControls();
  updateSplitButton();
}

// Listen for live progress updates from background
// eslint-disable-next-line @typescript-eslint/no-explicit-any
ext.runtime.onMessage.addListener((msg: any) => {
  if (msg?.type === "download:update" && msg.state?.videoId === currentVideoId) {
    downloadState = msg.state as DownloadState;
    updateSplitButton();
    updatePopover();
  }
});

// Close popover on Escape or outside click
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && popoverOpen) setPopoverOpen(false);
});
// Close on outside press. Capture-phase pointerdown, because YouTube's player swallows
// clicks on the video, which left the popover (and its chevron) stuck open.
document.addEventListener(
  "pointerdown",
  (e) => {
    const path = e.composedPath();
    if (popoverOpen && mountEl && !path.includes(mountEl) && !popHost.contains(path)) {
      setPopoverOpen(false);
    }
  },
  true,
);

window.addEventListener("yt-navigate-finish", () => void syncCurrentVideo());
window.addEventListener("popstate", () => void syncCurrentVideo());

const observer = new MutationObserver(() => {
  if (isWatchOrLiveUrl(location.href) && !document.getElementById(HOST_ID)) {
    mountIntoPlayerControls();
  }
});
observer.observe(document.documentElement, { childList: true, subtree: true });

const themeObserver = new MutationObserver(() => syncTheme());
themeObserver.observe(document.documentElement, {
  attributes: true,
  attributeFilter: ["dark", "style"],
});
window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => syncTheme());

void syncCurrentVideo();
