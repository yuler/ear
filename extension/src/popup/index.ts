import { ext } from "../shared/browser";
import { getDefaults, saveDefaults } from "../shared/defaults";
import {
  captionTrackId,
  extractYouTubeVideoId,
  type DownloadState,
  type ParsedVideo,
} from "../shared/protocol";
import { EAR_BRAND_LOGO_SVG, renderPopover } from "../content/popover";
import { POPUP_STYLES } from "../content/styles";
import { renderInfoFooterHtml, renderTaskListHtml } from "./taskList";

const styleEl = document.createElement("style");
styleEl.textContent = POPUP_STYLES;
document.head.appendChild(styleEl);

const app = document.getElementById("app")!;

let videoId: string | null = null;
let tabUrl = "";
let pageTitle = "";
let cliConnected = true;
let cliVersion = "";
let cliIsDev = false;
let cliLibraryDir: string | null = null;
let parsing = false;
const extVersion = ext.runtime.getManifest?.()?.version || "0.0.0";
const extIsDev = extVersion === "0.0.0";
let parsed: ParsedVideo | null = null;
let parseError: string | null = null;
let selectedQuality = "720p";
let selectedTrack: string | null = null;
let rememberDefault = true;
const downloads = new Map<string, DownloadState>();

function esc(s: string): string {
  return s
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function bindTaskListEvents(root: ParentNode) {
  root.querySelector('[data-act="clear-finished"]')?.addEventListener("click", () => {
    void clearFinishedDownloads();
  });
  root.querySelectorAll<HTMLElement>(".task-item.is-clickable[data-task-vid]").forEach((el) => {
    const vid = el.dataset.taskVid;
    if (!vid) return;
    const open = () => void jumpToVideo(vid);
    el.addEventListener("click", open);
    el.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        open();
      }
    });
  });
}

async function jumpToVideo(targetVideoId: string) {
  const tabs: Array<{ id?: number; windowId?: number; url?: string }> = await new Promise((resolve) =>
    ext.tabs.query({ url: ["https://www.youtube.com/*", "https://m.youtube.com/*"] }, resolve),
  );
  const match = tabs?.find((t) => t.id != null && extractYouTubeVideoId(t.url) === targetVideoId);
  if (match?.id != null) {
    ext.tabs.update(match.id, { active: true });
    if (match.windowId != null) {
      ext.windows?.update?.(match.windowId, { focused: true });
    }
  } else {
    ext.tabs.create({ url: `https://www.youtube.com/watch?v=${targetVideoId}` });
  }
  window.close();
}

async function clearFinishedDownloads() {
  const res = await ext.runtime.sendMessage({ type: "downloads:clearFinished" }).catch(() => null);
  if (Array.isArray(res?.downloads)) {
    downloads.clear();
    for (const dl of res.downloads as DownloadState[]) {
      downloads.set(dl.videoId, dl);
    }
  }
  render();
}

function render() {
  const allDownloads = Array.from(downloads.values());
  const currentDownload = videoId ? downloads.get(videoId) ?? null : null;
  const devBadge = extIsDev ? `<span class="badge-dev">DEV</span>` : "";
  const cliStatus = cliConnected
    ? cliIsDev
      ? "● CLI 已连接 · DEV"
      : "● CLI 已连接"
    : "● 未连接 CLI";
  const footerHtml = renderInfoFooterHtml({
    extVersion,
    extIsDev,
    cliConnected,
    cliVersion,
    cliIsDev,
    libraryDir: cliLibraryDir,
  });

  if (!videoId) {
    const taskHtml = renderTaskListHtml(allDownloads, null, false);
    const bodyHtml = taskHtml
      ? `
        ${taskHtml}
        ${
          !cliConnected
            ? `<div class="cmd-box"><span>ear extension install</span><button class="copy-btn" id="copy-cmd">复制</button></div>`
            : ""
        }
      `
      : `
        <div class="empty">
          <div>打开任意 YouTube 视频页（<span class="badge-mono">/watch</span>、<span class="badge-mono">/live</span> 或 <span class="badge-mono">/shorts</span>），图标会自动亮起并支持一键下载到 Ear 本地库。</div>
          ${
            !cliConnected
              ? `<div class="cmd-box"><span>ear extension install</span><button class="copy-btn" id="copy-cmd">复制</button></div>`
              : ""
          }
        </div>
      `;
    app.innerHTML = `
      <div class="pop-head">
        <div class="pop-head-l">${EAR_BRAND_LOGO_SVG}<span class="pop-head-title">Ear 浏览器插件</span>${devBadge}</div>
        <span class="badge-cli ${cliConnected ? "" : "warn"}">${cliStatus}</span>
      </div>
      ${bodyHtml}
      ${footerHtml}
    `;
    document.getElementById("copy-cmd")?.addEventListener("click", (e) => {
      const btn = e.currentTarget as HTMLButtonElement;
      navigator.clipboard?.writeText("ear extension install").then(() => {
        btn.textContent = "已复制";
        setTimeout(() => (btn.textContent = "复制"), 1500);
      });
    });
    bindTaskListEvents(app);
    return;
  }

  // On a YouTube video page where the current video is already downloading or done:
  // merge it into the unified task list, pinned at the top with a left highlight bar.
  if (cliConnected && currentDownload && (currentDownload.status === "downloading" || currentDownload.status === "done")) {
    const redownloadBtn =
      currentDownload.status === "done"
        ? `<button class="refresh-btn" id="redownload-current" title="强制重新下载并覆盖本地文件">↻ 重新下载</button>`
        : "";
    app.innerHTML = `
      <div class="pop-head">
        <div class="pop-head-l">
          ${EAR_BRAND_LOGO_SVG}
          <span class="pop-head-title">${currentDownload.status === "done" && currentDownload.alreadyExists ? "已在 Ear 本地库" : "YouTube 当前页"}</span>
          ${devBadge}
          <span class="badge-mono">${esc(videoId)}</span>
        </div>
        ${redownloadBtn || `<span class="badge-cli">${cliStatus}</span>`}
      </div>
      ${renderTaskListHtml(allDownloads, videoId, false)}
      ${footerHtml}
    `;
    document.getElementById("redownload-current")?.addEventListener("click", () => {
      void startDownload(true);
    });
    bindTaskListEvents(app);
    return;
  }

  // Otherwise render the current video form (or CLI disconnected view) on top,
  // with any background tasks below, and the version/info footer at the bottom.
  app.innerHTML = `<div id="pop-main"></div><div id="pop-extra"></div>`;
  const mainEl = document.getElementById("pop-main")!;
  const extraEl = document.getElementById("pop-extra")!;

  renderPopover(
    mainEl,
    {
      videoId,
      pageTitle,
      cliConnected,
      cliIsDev,
      extIsDev,
      parsing,
      parsed,
      parseError,
      selectedQuality,
      selectedTrack,
      rememberDefault,
      download: currentDownload,
    },
    {
      onSelectQuality: (q) => {
        selectedQuality = q;
        render();
      },
      onSelectTrack: (t) => {
        selectedTrack = t;
        render();
      },
      onToggleRemember: (checked) => {
        rememberDefault = checked;
      },
      onDownload: () => {
        void startDownload();
      },
      onRetryConnect: () => {
        void bootstrap();
      },
      onRefresh: () => {
        void runParse(true);
      },
    },
  );

  extraEl.innerHTML = `${renderTaskListHtml(allDownloads, videoId, true)}${footerHtml}`;
  bindTaskListEvents(extraEl);
}

async function startDownload(force = false) {
  if (!videoId) return;
  if (rememberDefault) {
    await saveDefaults({ quality: selectedQuality, captionTrack: selectedTrack });
  }
  const res = await ext.runtime
    .sendMessage({
      type: "video:download",
      videoId,
      title: parsed?.title || pageTitle || videoId,
      quality: selectedQuality,
      captionTrack: selectedTrack,
      force,
    })
    .catch(() => ({ ok: false, disconnected: true }));

  if (res?.disconnected) {
    cliConnected = false;
  } else if (res?.state) {
    const st = res.state as DownloadState;
    downloads.set(st.videoId, st);
  }
  render();
}

async function runParse(force = false) {
  if (!videoId || !cliConnected || parsing) return;
  if (!force && parsed) return;

  parsing = true;
  parseError = null;
  if (force) {
    parsed = null;
  }
  render();
  const res = await ext.runtime
    .sendMessage({ type: "video:parse", url: tabUrl, videoId, force })
    .catch(() => ({ ok: false, disconnected: true }));
  parsing = false;
  if (res?.disconnected) {
    cliConnected = false;
  } else if (res?.ok && res.video) {
    parsed = res.video as ParsedVideo;
    if (
      (!selectedTrack ||
        !parsed.captionTracks?.some((t) => captionTrackId(t) === selectedTrack)) &&
      parsed.captionTracks?.length
    ) {
      const manualEn = parsed.captionTracks.find((t) => t.languageCode.startsWith("en") && t.kind !== "asr");
      const anyEn = parsed.captionTracks.find((t) => t.languageCode.startsWith("en"));
      selectedTrack = captionTrackId(manualEn || anyEn || parsed.captionTracks[0]);
    }
  } else {
    parseError = res?.error || "解析视频信息失败";
  }
  render();
}

async function bootstrap() {
  const defaults = await getDefaults();
  selectedQuality = defaults.quality;
  selectedTrack = defaults.captionTrack;

  const tabs: Array<{ url?: string; title?: string }> = await new Promise((resolve) =>
    ext.tabs.query({ active: true, currentWindow: true }, resolve),
  );
  const activeTab = tabs?.[0];
  tabUrl = activeTab?.url || "";
  pageTitle = (activeTab?.title || "").replace(/ - YouTube$/, "").trim();
  videoId = extractYouTubeVideoId(tabUrl);

  const ping = await ext.runtime.sendMessage({ type: "cli:ping" }).catch(() => ({ connected: false }));
  cliConnected = Boolean(ping?.connected);
  cliVersion = typeof ping?.version === "string" ? ping.version : "";
  cliIsDev = Boolean(ping?.isDev);
  cliLibraryDir = typeof ping?.libraryDir === "string" ? ping.libraryDir : null;

  const state = await ext.runtime
    .sendMessage({ type: "video:state", videoId })
    .catch(() => null);
  if (state?.parsed) parsed = state.parsed;
  if (Array.isArray(state?.downloads)) {
    downloads.clear();
    for (const dl of state.downloads as DownloadState[]) {
      downloads.set(dl.videoId, dl);
    }
  }
  render();

  const currentDl = videoId ? downloads.get(videoId) ?? null : null;
  if (videoId && cliConnected && !parsed && currentDl?.status !== "done") {
    await runParse(false);
  }
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
ext.runtime.onMessage.addListener((msg: any) => {
  if (msg?.type === "download:update" && msg.state?.videoId) {
    downloads.set(msg.state.videoId, msg.state as DownloadState);
    render();
  } else if (msg?.type === "downloads:sync" && Array.isArray(msg.downloads)) {
    downloads.clear();
    for (const dl of msg.downloads as DownloadState[]) {
      downloads.set(dl.videoId, dl);
    }
    render();
  }
});

void bootstrap();
