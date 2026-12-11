export const NATIVE_HOST_NAME = "dev.yuler.ear";
export const EAR_WEBSITE_URL = "https://ear.yuler.dev/#download";

export interface QualityOption {
  id: string;
  label: string;
  mode: "video" | "audio";
  height?: number | null;
  mimeType?: string;
  ext?: string;
  sizeBytes?: number | null;
}

export interface CaptionTrack {
  languageCode: string;
  name: string;
  baseUrl?: string;
  kind?: string | null;
}

export interface ParsedVideo {
  videoId: string;
  title: string;
  author?: string | null;
  durationMs?: number | null;
  thumbnailUrl?: string;
  qualities?: QualityOption[];
  captionTracks?: CaptionTrack[];
}

export interface DownloadState {
  videoId: string;
  title?: string;
  startedAt?: number;
  status: "idle" | "downloading" | "done" | "error";
  percent: number;
  speedBps: number;
  downloadedBytes: number;
  totalBytes: number;
  etaSeconds: number | null;
  quality: string;
  captionTrack: string | null;
  message?: string;
  outputPath?: string;
  alreadyExists?: boolean;
}

export interface UserDefaults {
  quality: string;
  captionTrack: string | null;
}

export function extractYouTubeVideoId(urlStr: string | undefined | null): string | null {
  if (!urlStr) return null;
  try {
    const url = new URL(urlStr);
    const host = url.hostname.toLowerCase();
    if (host !== "www.youtube.com" && host !== "youtube.com" && host !== "m.youtube.com") {
      return null;
    }
    if (url.pathname === "/watch") {
      const v = url.searchParams.get("v");
      return v && /^[A-Za-z0-9_-]{11}$/.test(v) ? v : null;
    }
    const match = url.pathname.match(/^\/(?:shorts|live|embed)\/([A-Za-z0-9_-]{11})(?:\/|$)/);
    return match ? match[1] : null;
  } catch {
    return null;
  }
}

export function isWatchOrLiveUrl(urlStr: string | undefined | null): boolean {
  if (!urlStr) return false;
  try {
    const url = new URL(urlStr);
    const host = url.hostname.toLowerCase();
    if (host !== "www.youtube.com" && host !== "youtube.com" && host !== "m.youtube.com") {
      return false;
    }
    if (url.pathname === "/watch") {
      return extractYouTubeVideoId(urlStr) !== null;
    }
    return /^\/live\/[A-Za-z0-9_-]{11}(?:\/|$)/.test(url.pathname);
  } catch {
    return false;
  }
}

export function captionTrackId(track: CaptionTrack): string {
  const kind = track.kind === "asr" ? "asr" : "manual";
  return `${track.languageCode}:${kind}`;
}

export function isAutoTrack(track: CaptionTrack): boolean {
  return track.kind === "asr";
}

export function formatBytes(bytes: number | null | undefined): string {
  if (!bytes || bytes <= 0) return "";
  const mb = bytes / (1024 * 1024);
  if (mb >= 1024) return `${(mb / 1024).toFixed(1)} GB`;
  if (mb >= 10) return `${Math.round(mb)} MB`;
  return `${mb.toFixed(1)} MB`;
}

export function formatSpeed(bps: number | null | undefined): string {
  if (!bps || bps <= 0) return "";
  const mbps = bps / (1024 * 1024);
  if (mbps >= 1) return `${mbps.toFixed(1)} MB/s`;
  return `${Math.round(bps / 1024)} KB/s`;
}

export function formatDuration(ms: number | null | undefined): string {
  if (!ms || ms <= 0) return "";
  const totalSec = Math.floor(ms / 1000);
  const h = Math.floor(totalSec / 3600);
  const m = Math.floor((totalSec % 3600) / 60);
  const s = totalSec % 60;
  const pad = (n: number) => String(n).padStart(2, "0");
  return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`;
}

export function formatEta(sec: number | null | undefined): string {
  if (sec == null || sec < 0) return "";
  const m = Math.floor(sec / 60);
  const s = Math.floor(sec % 60);
  return `ETA ${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
}

export function formatVersionLabel(version: string | undefined | null, isDev?: boolean): string {
  const clean = (version || "").trim();
  if (isDev || !clean || clean === "0.0.0") return "DEV";
  return clean.startsWith("v") ? clean : `v${clean}`;
}

export function shortenPath(rawPath: string | undefined | null): string {
  if (!rawPath) return "";
  const trimmed = rawPath.trim();
  if (!trimmed) return "";
  const homeMatch = trimmed.match(/^(?:\/Users\/[^/]+|\/home\/[^/]+|[A-Za-z]:\\Users\\[^\\]+)(.*)$/);
  if (homeMatch) {
    return `~${homeMatch[1].replaceAll("\\", "/")}`;
  }
  return trimmed;
}

export function sortDownloads(
  downloads: DownloadState[],
  currentVideoId?: string | null,
): DownloadState[] {
  const rank = (dl: DownloadState): number => {
    if (currentVideoId && dl.videoId === currentVideoId) return 0;
    if (dl.status === "downloading") return 1;
    if (dl.status === "error") return 2;
    return 3;
  };
  return [...downloads].sort((a, b) => {
    const r = rank(a) - rank(b);
    if (r !== 0) return r;
    return (b.startedAt ?? 0) - (a.startedAt ?? 0);
  });
}

export function aggregateDownloadingPercent(downloads: Iterable<DownloadState>): number | null {
  let sum = 0;
  let count = 0;
  for (const dl of downloads) {
    if (dl.status === "downloading") {
      sum += Math.min(100, Math.max(0, Number(dl.percent) || 0));
      count += 1;
    }
  }
  if (count === 0) return null;
  return Math.round(sum / count);
}
