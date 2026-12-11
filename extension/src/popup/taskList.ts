import {
  formatBytes,
  formatEta,
  formatSpeed,
  formatVersionLabel,
  shortenPath,
  sortDownloads,
  type DownloadState,
} from "../shared/protocol";

function esc(s: string): string {
  return s
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

export interface PopupInfoModel {
  extVersion: string;
  extIsDev: boolean;
  cliConnected: boolean;
  cliVersion: string;
  cliIsDev: boolean;
  libraryDir: string | null;
}

export function renderTaskListHtml(
  downloads: DownloadState[],
  currentVideoId: string | null,
  withDivider = false,
): string {
  const ordered = sortDownloads(downloads, currentVideoId);
  if (ordered.length === 0) return "";

  const activeCount = ordered.filter((d) => d.status === "downloading").length;
  const hasFinished = ordered.some((d) => d.status === "done" || d.status === "error");
  const summary = activeCount > 0 ? `${activeCount} 进行中` : `共 ${ordered.length} 项`;

  const rows = ordered
    .map((dl) => {
      const isCurrent = Boolean(currentVideoId && dl.videoId === currentVideoId);
      const pct = Math.min(100, Math.max(0, Math.round(dl.percent)));
      const speed = formatSpeed(dl.speedBps);
      const bytes =
        dl.totalBytes > 0
          ? `${formatBytes(dl.downloadedBytes)} / ${formatBytes(dl.totalBytes)}`
          : formatBytes(dl.downloadedBytes);
      const eta = dl.status === "downloading" ? formatEta(dl.etaSeconds) : "";

      const statusBadge =
        dl.status === "done"
          ? `<span class="badge-cli">✓ 完成</span>`
          : dl.status === "error"
            ? `<span class="badge-cli err">✕ 失败</span>`
            : `<span class="badge-cli">${pct}%</span>`;

      const trackClass =
        dl.status === "done" ? "prog-track done" : dl.status === "error" ? "prog-track err" : "prog-track";

      const metaLeft =
        dl.status === "done"
          ? "✓ 已写入 Ear 本地库"
          : dl.status === "error"
            ? dl.message || "下载失败"
            : [bytes, speed].filter(Boolean).join(" · ") || dl.message || "准备中…";

      const classes = ["task-item", isCurrent ? "is-current" : "is-clickable"].join(" ");
      const title = dl.title || dl.videoId;
      const spec = `${dl.quality}${dl.captionTrack ? ` · ${dl.captionTrack}` : ""}`;

      return `
        <div class="${classes}" data-task-vid="${esc(dl.videoId)}" ${isCurrent ? "" : 'role="button" tabindex="0" title="跳转到该 YouTube 视频页"'}>
          <div class="task-row-top">
            <div class="task-title-wrap">
              ${isCurrent ? `<span class="badge-cur">当前</span>` : ""}
              <span class="task-title" title="${esc(title)}">${esc(title)}</span>
            </div>
            ${statusBadge}
          </div>
          <div class="${trackClass}"><i style="width:${dl.status === "done" ? 100 : pct}%"></i></div>
          <div class="prog-meta">
            <span class="task-meta-l">${esc(spec)} · ${esc(metaLeft)}</span>
            <span>${esc(eta)}</span>
          </div>
        </div>
      `;
    })
    .join("");

  return `
    <div class="task-sec${withDivider ? " with-divider" : ""}">
      <div class="task-head">
        <div class="task-head-l">
          <span class="task-head-title">下载任务</span>
          <span class="badge-mono">${esc(summary)}</span>
        </div>
        ${hasFinished ? `<button class="task-clear" data-act="clear-finished">清除已结束</button>` : ""}
      </div>
      <div class="task-list">${rows}</div>
    </div>
  `;
}

export function renderInfoFooterHtml(info: PopupInfoModel): string {
  const extLabel = formatVersionLabel(info.extVersion, info.extIsDev);
  const cliLabel = info.cliConnected
    ? `CLI ${formatVersionLabel(info.cliVersion, info.cliIsDev)}`
    : "CLI 未连接";
  const shortLib = shortenPath(info.libraryDir);

  return `
    <div class="pop-info-bar">
      <span class="info-vers">插件 ${esc(extLabel)} · ${esc(cliLabel)}</span>
      ${shortLib ? `<span class="info-path" title="${esc(info.libraryDir || "")}">${esc(shortLib)}</span>` : ""}
    </div>
  `;
}
