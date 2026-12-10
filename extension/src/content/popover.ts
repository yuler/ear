import {
  captionTrackId,
  EAR_WEBSITE_URL,
  formatBytes,
  formatDuration,
  formatEta,
  formatSpeed,
  isAutoTrack,
  type CaptionTrack,
  type DownloadState,
  type ParsedVideo,
  type QualityOption,
} from "../shared/protocol";

const FALLBACK_QUALITIES: QualityOption[] = [
  { id: "360p", label: "360p", mode: "video" },
  { id: "720p", label: "720p", mode: "video" },
  { id: "1080p", label: "1080p", mode: "video" },
  { id: "audio", label: "Audio M4A", mode: "audio" },
];

export interface PopoverModel {
  videoId: string;
  pageTitle: string;
  cliConnected: boolean;
  parsing: boolean;
  parsed: ParsedVideo | null;
  parseError: string | null;
  selectedQuality: string;
  selectedTrack: string | null;
  rememberDefault: boolean;
  download: DownloadState | null;
}

export interface PopoverCallbacks {
  onSelectQuality: (id: string) => void;
  onSelectTrack: (trackId: string) => void;
  onToggleRemember: (checked: boolean) => void;
  onDownload: () => void;
  onRetryConnect: () => void;
}

function esc(s: string): string {
  return s
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

export function renderPopover(container: HTMLElement, model: PopoverModel, cb: PopoverCallbacks) {
  if (!model.cliConnected) {
    container.innerHTML = `
      <div class="pop-head">
        <div class="pop-head-l"><span>Ear Native Host 未注册</span></div>
        <span class="badge-cli warn">● 未连接 CLI</span>
      </div>
      <div style="font-size:11px;color:var(--dim);line-height:1.45">
        插件通过 Native Messaging 调用本地 <span class="badge-mono">ear</span> CLI。在终端运行一次即可绑定当前浏览器：
      </div>
      <div class="cmd-box">
        <span>ear extension install</span>
        <button class="copy-btn" data-act="copy">复制</button>
      </div>
      <div class="pop-foot">
        <a class="btn-sec" href="${EAR_WEBSITE_URL}" target="_blank" rel="noopener noreferrer">去官网下载 Ear</a>
        <button class="btn-pri" data-act="retry">↻ 重新检测</button>
      </div>
    `;
    container.querySelector('[data-act="copy"]')?.addEventListener("click", (e) => {
      const btn = e.currentTarget as HTMLButtonElement;
      navigator.clipboard?.writeText("ear extension install").then(() => {
        btn.textContent = "已复制";
        setTimeout(() => (btn.textContent = "复制"), 1500);
      });
    });
    container.querySelector('[data-act="retry"]')?.addEventListener("click", () => cb.onRetryConnect());
    return;
  }

  const dl = model.download;
  if (dl && (dl.status === "downloading" || dl.status === "done")) {
    const pct = Math.min(100, Math.max(0, Math.round(dl.percent)));
    const speed = formatSpeed(dl.speedBps);
    const bytes = dl.totalBytes > 0
      ? `${formatBytes(dl.downloadedBytes)} / ${formatBytes(dl.totalBytes)}`
      : formatBytes(dl.downloadedBytes);
    const eta = formatEta(dl.etaSeconds);
    container.innerHTML = `
      <div class="pop-head">
        <div class="pop-head-l">
          <span>${dl.status === "done" ? "下载已完成" : "正在调用 ear download"}</span>
          <span class="badge-mono">${esc(dl.quality)}${dl.captionTrack ? ` · ${esc(dl.captionTrack)}` : ""}</span>
        </div>
        <span class="badge-cli">${dl.status === "done" ? "✓ 完成" : `${pct}%`}</span>
      </div>
      <div class="prog-track"><i style="width:${pct}%"></i></div>
      <div class="prog-meta">
        <span>${esc([bytes, speed].filter(Boolean).join(" · ") || dl.message || "准备中…")}</span>
        <span>${esc(eta)}</span>
      </div>
      <div class="done-banner">
        <span>${dl.status === "done" ? "✓ 已写入 Ear 桌面端本地库" : "✓ 完成后自动写入 Ear 本地库"}</span>
        <span class="badge-mono">library/${esc(model.videoId)}</span>
      </div>
    `;
    return;
  }

  const video = model.parsed;
  const title = video?.title || model.pageTitle || model.videoId;
  const author = video?.author || "YouTube";
  const thumb = video?.thumbnailUrl || `https://i.ytimg.com/vi/${model.videoId}/hqdefault.jpg`;
  const dur = formatDuration(video?.durationMs);

  const qualities: QualityOption[] =
    video?.qualities && video.qualities.length > 0
      ? video.qualities.filter((q) => ["360p", "480p", "720p", "1080p", "audio"].includes(q.id))
      : FALLBACK_QUALITIES;

  const tracks: CaptionTrack[] = video?.captionTracks ?? [];
  const manualCount = tracks.filter((t) => !isAutoTrack(t)).length;
  const ccCount = tracks.filter((t) => isAutoTrack(t)).length;
  const visibleTracks = tracks.slice(0, 4);

  const qualityPills = qualities
    .map((q) => {
      const sel = q.id === model.selectedQuality ? " sel" : "";
      const size = formatBytes(q.sizeBytes);
      const label = q.id === "audio" ? "Audio M4A" : q.id;
      return `<button class="opt-pill${sel}" data-q="${esc(q.id)}">${esc(label)}${size ? ` · ${esc(size)}` : ""}</button>`;
    })
    .join("");

  const trackPills = model.parsing
    ? `<span class="badge-mono">字幕解析中…</span>`
    : visibleTracks.length > 0
      ? visibleTracks
          .map((t) => {
            const tid = captionTrackId(t);
            const sel = tid === model.selectedTrack ? " sel" : "";
            const badge = isAutoTrack(t) ? "CC" : "人工";
            return `<button class="opt-pill${sel}" data-t="${esc(tid)}">${esc(t.name || t.languageCode)}<span class="tag">${badge}</span></button>`;
          })
          .join("")
      : `<span class="badge-mono">未检测到字幕（将仅下载音视频）</span>`;

  container.innerHTML = `
    <div class="pop-head">
      <div class="pop-head-l">
        <span>YouTube 当前页</span>
        <span class="badge-mono">${esc(model.videoId)}</span>
      </div>
      <span class="badge-cli">● CLI 已连接</span>
    </div>
    <div class="pop-video">
      <div class="pop-thumb">
        <img src="${esc(thumb)}" alt="" />
        ${dur ? `<span class="dur">${esc(dur)}</span>` : ""}
      </div>
      <div class="pop-vmeta">
        <div class="pop-vtitle">${esc(title)}</div>
        <div class="pop-vsub">${esc(author)}${!model.parsing ? ` · 人工 ${manualCount} / CC ${ccCount}` : ""}</div>
      </div>
    </div>
    ${model.parseError ? `<div class="err-banner">${esc(model.parseError)}</div>` : ""}
    ${dl?.status === "error" && dl.message ? `<div class="err-banner">${esc(dl.message)}</div>` : ""}
    <div class="pop-sec">
      <div class="pop-label"><span>清晰度 / 格式</span><span>${model.parsing ? "ear parse…" : "ear parse"}</span></div>
      <div class="pill-row">${qualityPills}</div>
    </div>
    <div class="pop-sec">
      <div class="pop-label"><span>字幕轨道</span><span>优先人工字幕</span></div>
      <div class="pill-row">${trackPills}</div>
    </div>
    <div class="pop-foot">
      <label class="chk-label">
        <input type="checkbox" data-act="remember" ${model.rememberDefault ? "checked" : ""} />
        记住为默认快下模式
      </label>
      <button class="btn-pri" data-act="download">⬇ 下载到 Ear</button>
    </div>
  `;

  container.querySelectorAll<HTMLButtonElement>("[data-q]").forEach((btn) => {
    btn.addEventListener("click", () => cb.onSelectQuality(btn.dataset.q!));
  });
  container.querySelectorAll<HTMLButtonElement>("[data-t]").forEach((btn) => {
    btn.addEventListener("click", () => cb.onSelectTrack(btn.dataset.t!));
  });
  container.querySelector<HTMLInputElement>('[data-act="remember"]')?.addEventListener("change", (e) => {
    cb.onToggleRemember((e.currentTarget as HTMLInputElement).checked);
  });
  container.querySelector('[data-act="download"]')?.addEventListener("click", () => cb.onDownload());
}
