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

const styleEl = document.createElement("style");
styleEl.textContent = POPUP_STYLES;
document.head.appendChild(styleEl);

const app = document.getElementById("app")!;

let videoId: string | null = null;
let tabUrl = "";
let pageTitle = "";
let cliConnected = true;
let cliIsDev = false;
let parsing = false;
const extIsDev = (ext.runtime.getManifest?.()?.version || "0.0.0") === "0.0.0";
let parsed: ParsedVideo | null = null;
let parseError: string | null = null;
let selectedQuality = "720p";
let selectedTrack: string | null = null;
let rememberDefault = true;
let download: DownloadState | null = null;

function render() {
  if (!videoId) {
    const devBadge = extIsDev ? `<span class="badge-dev">DEV</span>` : "";
    const cliStatus = cliConnected
      ? (cliIsDev ? "● CLI 已连接 · DEV" : "● CLI 已连接")
      : "● 未连接 CLI";
    app.innerHTML = `
      <div class="pop-head">
        <div class="pop-head-l">${EAR_BRAND_LOGO_SVG}<span class="pop-head-title">Ear 浏览器插件</span>${devBadge}</div>
        <span class="badge-cli ${cliConnected ? "" : "warn"}">${cliStatus}</span>
      </div>
      <div class="empty">
        <div>打开任意 YouTube 视频页（<span class="badge-mono">/watch</span>、<span class="badge-mono">/live</span> 或 <span class="badge-mono">/shorts</span>），图标会自动亮起并支持一键下载到 Ear 本地库。</div>
        ${
          !cliConnected
            ? `<div class="cmd-box"><span>ear extension install</span><button class="copy-btn" id="copy-cmd">复制</button></div>`
            : ""
        }
      </div>
    `;
    document.getElementById("copy-cmd")?.addEventListener("click", (e) => {
      const btn = e.currentTarget as HTMLButtonElement;
      navigator.clipboard?.writeText("ear extension install").then(() => {
        btn.textContent = "已复制";
        setTimeout(() => (btn.textContent = "复制"), 1500);
      });
    });
    return;
  }

  renderPopover(
    app,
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
      download,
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
}

async function startDownload() {
  if (!videoId) return;
  if (rememberDefault) {
    await saveDefaults({ quality: selectedQuality, captionTrack: selectedTrack });
  }
  const res = await ext.runtime
    .sendMessage({
      type: "video:download",
      videoId,
      quality: selectedQuality,
      captionTrack: selectedTrack,
    })
    .catch(() => ({ ok: false, disconnected: true }));

  if (res?.disconnected) {
    cliConnected = false;
  } else if (res?.state) {
    download = res.state as DownloadState;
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
  cliIsDev = Boolean(ping?.isDev);

  if (videoId) {
    const state = await ext.runtime
      .sendMessage({ type: "video:state", videoId })
      .catch(() => null);
    if (state?.parsed) parsed = state.parsed;
    if (state?.download) download = state.download;
  }
  render();

  if (videoId && cliConnected && !parsed) {
    await runParse(false);
  }
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
ext.runtime.onMessage.addListener((msg: any) => {
  if (msg?.type === "download:update" && msg.state?.videoId === videoId) {
    download = msg.state as DownloadState;
    render();
  }
});

void bootstrap();
