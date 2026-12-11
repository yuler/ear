import { ext } from "../shared/browser";
import { renderActionIcon, type IconOverlay } from "./actionIcon";
import {
  aggregateDownloadingPercent,
  extractYouTubeVideoId,
  NATIVE_HOST_NAME,
  type DownloadState,
  type ParsedVideo,
} from "../shared/protocol";

const ACTIVE_ICONS = {
  16: "icons/active-16.png",
  32: "icons/active-32.png",
  48: "icons/active-48.png",
  128: "icons/active-128.png",
};

const MUTED_ICONS = {
  16: "icons/muted-16.png",
  32: "icons/muted-32.png",
  48: "icons/muted-48.png",
  128: "icons/muted-128.png",
};

// eslint-disable-next-line @typescript-eslint/no-explicit-any
let nativePort: any = null;
let cliConnected = false;
let cliVersion = "";
let cliIsDev = false;
let cliLibraryDir: string | null = null;
let seq = 0;

interface PendingRequest {
  type: "ping" | "parse" | "download" | "check";
  videoId?: string;
  tabId?: number;
  resolve?: (value: unknown) => void;
}

const pending = new Map<string, PendingRequest>();
const parsedCache = new Map<string, ParsedVideo>();
const downloadStates = new Map<string, DownloadState>();

function nextId(): string {
  seq += 1;
  return `ear-${Date.now()}-${seq}`;
}

function syncAllTabActions() {
  ext.tabs.query({}, (tabs: Array<{ id?: number; url?: string }>) => {
    for (const tab of tabs || []) {
      if (tab.id != null) {
        syncTabAction(tab.id, tab.url);
      }
    }
  });
}

function broadcastState(videoId: string) {
  const state = downloadStates.get(videoId);
  if (!state) return;
  ext.runtime.sendMessage({ type: "download:update", state }).catch(() => {});
  ext.tabs.query({}, (tabs: Array<{ id?: number; url?: string }>) => {
    for (const tab of tabs || []) {
      if (tab.id == null) continue;
      if (extractYouTubeVideoId(tab.url) === videoId) {
        ext.tabs.sendMessage(tab.id, { type: "download:update", state }).catch(() => {});
      }
      syncTabAction(tab.id, tab.url);
    }
  });
}

const iconKeys = new Map<number, string>();

function clearBadge(tabId: number) {
  ext.action.setBadgeText({ tabId, text: "" }).catch?.(() => {});
}

function overlayFor(dl: DownloadState | undefined): IconOverlay | null {
  if (dl?.status === "downloading") return { kind: "progress", percent: Math.round(dl.percent) };
  if (dl?.status === "done") return { kind: "done" };
  if (dl?.status === "error") return { kind: "error" };
  return null;
}

function syncTabAction(tabId: number, url?: string) {
  clearBadge(tabId);
  const videoId = extractYouTubeVideoId(url);
  const videoOverlay = videoId ? overlayFor(downloadStates.get(videoId)) : null;
  const bgPercent = !videoOverlay ? aggregateDownloadingPercent(downloadStates.values()) : null;
  const overlay: IconOverlay | null =
    videoOverlay ?? (bgPercent !== null ? { kind: "progress", percent: bgPercent } : null);
  const key = overlay ? JSON.stringify(overlay) : videoId ? "active" : "muted";
  if (iconKeys.get(tabId) === key) return;
  iconKeys.set(tabId, key);

  if (!overlay) {
    ext.action.setIcon({ tabId, path: videoId ? ACTIVE_ICONS : MUTED_ICONS }).catch?.(() => {});
    return;
  }
  void renderActionIcon(ACTIVE_ICONS, overlay)
    .then((imageData) => {
      // A newer state may have landed while this one was rendering.
      if (iconKeys.get(tabId) === key) return ext.action.setIcon({ tabId, imageData });
    })
    .catch(() => {
      iconKeys.delete(tabId);
      ext.action.setIcon({ tabId, path: ACTIVE_ICONS }).catch?.(() => {});
    });
}

function ensurePort() {
  if (nativePort) return nativePort;
  try {
    nativePort = ext.runtime.connectNative(NATIVE_HOST_NAME);
  } catch {
    cliConnected = false;
    nativePort = null;
    return null;
  }

  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  nativePort.onMessage.addListener((msg: any) => {
    if (!msg || typeof msg !== "object") return;
    const reqId = typeof msg.id === "string" ? msg.id : "";
    const req = pending.get(reqId);

    if (msg.type === "pong") {
      cliConnected = true;
      cliVersion = typeof msg.version === "string" ? msg.version : "";
      cliIsDev = Boolean(msg.isDev);
      cliLibraryDir = typeof msg.libraryDir === "string" ? msg.libraryDir : null;
      if (req?.resolve) {
        req.resolve({ connected: true, version: cliVersion, isDev: cliIsDev, libraryDir: cliLibraryDir });
        pending.delete(reqId);
      }
      return;
    }

    if (req?.type === "check") {
      req.resolve?.(msg);
      pending.delete(reqId);
      return;
    }

    if (req?.type === "parse") {
      if (msg.type === "result" && msg.video) {
        const video = msg.video as ParsedVideo;
        parsedCache.set(video.videoId, video);
        req.resolve?.({ ok: true, video });
        pending.delete(reqId);
      } else if (msg.type === "error") {
        req.resolve?.({ ok: false, error: msg.message || "Parse failed" });
        pending.delete(reqId);
      }
      return;
    }

    if (req?.type === "download" && req.videoId) {
      const prev = downloadStates.get(req.videoId) ?? {
        videoId: req.videoId,
        status: "downloading",
        percent: 0,
        speedBps: 0,
        downloadedBytes: 0,
        totalBytes: 0,
        etaSeconds: null,
        quality: "720p",
        captionTrack: null,
      };

      if (msg.type === "progress") {
        downloadStates.set(req.videoId, {
          ...prev,
          status: "downloading",
          percent: Number(msg.percent ?? prev.percent) || 0,
          speedBps: Number(msg.speedBps ?? prev.speedBps) || 0,
          downloadedBytes: Number(msg.downloadedBytes ?? prev.downloadedBytes) || 0,
          totalBytes: Number(msg.totalBytes ?? prev.totalBytes) || 0,
          etaSeconds: typeof msg.etaSeconds === "number" ? msg.etaSeconds : prev.etaSeconds,
          message: typeof msg.message === "string" ? msg.message : prev.message,
        });
        broadcastState(req.videoId);
      } else if (msg.type === "done" || msg.type === "result") {
        const alreadyExists = Boolean(msg.alreadyExists);
        downloadStates.set(req.videoId, {
          ...prev,
          status: "done",
          percent: 100,
          speedBps: 0,
          etaSeconds: 0,
          outputPath: typeof msg.path === "string" ? msg.path : prev.outputPath,
          alreadyExists,
          message: alreadyExists ? "已在 Ear 本地库" : "Saved to Ear library",
        });
        broadcastState(req.videoId);
        pending.delete(reqId);
      } else if (msg.type === "error") {
        downloadStates.set(req.videoId, {
          ...prev,
          status: "error",
          message: typeof msg.message === "string" ? msg.message : "Download failed",
        });
        broadcastState(req.videoId);
        pending.delete(reqId);
      }
    }
  });

  nativePort.onDisconnect.addListener(() => {
    cliConnected = false;
    nativePort = null;
    for (const [id, req] of pending.entries()) {
      if (req.type === "ping") {
        req.resolve?.({ connected: false });
      } else if (req.type === "check") {
        req.resolve?.({ status: "none", exists: false });
      } else if (req.type === "parse") {
        req.resolve?.({ ok: false, disconnected: true, error: "Ear Native Host not connected" });
      } else if (req.type === "download" && req.videoId) {
        const prev = downloadStates.get(req.videoId);
        if (prev && prev.status === "downloading") {
          downloadStates.set(req.videoId, {
            ...prev,
            status: "error",
            message: "Ear Native Host disconnected",
          });
          broadcastState(req.videoId);
        }
      }
      pending.delete(id);
    }
  });

  return nativePort;
}

function pingHost(): Promise<{ connected: boolean; version?: string; libraryDir?: string | null }> {
  const port = ensurePort();
  if (!port) return Promise.resolve({ connected: false });
  return new Promise((resolve) => {
    const id = nextId();
    const timer = setTimeout(() => {
      if (pending.has(id)) {
        pending.delete(id);
        resolve({ connected: false });
      }
    }, 2500);
    pending.set(id, {
      type: "ping",
      resolve: (val) => {
        clearTimeout(timer);
        resolve(val as { connected: boolean; version?: string; libraryDir?: string | null });
      },
    });
    try {
      port.postMessage({ id, type: "ping" });
    } catch {
      clearTimeout(timer);
      pending.delete(id);
      resolve({ connected: false });
    }
  });
}

function parseVideo(
  url: string,
  videoId: string,
  force = false,
): Promise<{ ok: boolean; video?: ParsedVideo; error?: string; disconnected?: boolean }> {
  if (force) {
    parsedCache.delete(videoId);
  } else {
    const cached = parsedCache.get(videoId);
    if (cached) return Promise.resolve({ ok: true, video: cached });
  }

  const port = ensurePort();
  if (!port) return Promise.resolve({ ok: false, disconnected: true, error: "Ear Native Host not connected" });

  return new Promise((resolve) => {
    const id = nextId();
    pending.set(id, {
      type: "parse",
      videoId,
      resolve: (val) => resolve(val as { ok: boolean; video?: ParsedVideo; error?: string; disconnected?: boolean }),
    });
    try {
      port.postMessage({ id, type: "parse", url });
    } catch {
      pending.delete(id);
      resolve({ ok: false, disconnected: true, error: "Failed to reach Ear Native Host" });
    }
  });
}

function checkLibraryStatus(videoId: string): Promise<DownloadState | null> {
  const existing = downloadStates.get(videoId);
  if (existing?.status === "downloading") {
    return Promise.resolve(existing);
  }
  const port = ensurePort();
  if (!port) return Promise.resolve(existing ?? null);

  return new Promise((resolve) => {
    const id = nextId();
    const timer = setTimeout(() => {
      if (pending.has(id)) {
        pending.delete(id);
        resolve(downloadStates.get(videoId) ?? null);
      }
    }, 1500);
    pending.set(id, {
      type: "check",
      videoId,
      resolve: (raw) => {
        clearTimeout(timer);
        const msg = (raw && typeof raw === "object" ? raw : {}) as {
          status?: string;
          exists?: boolean;
          title?: string;
          quality?: string;
          path?: string;
          sizeBytes?: number;
          percent?: number;
          downloadedBytes?: number;
          totalBytes?: number;
          speedBps?: number;
          etaSeconds?: number | null;
        };
        if (msg.status === "ready" && msg.exists) {
          const prev = downloadStates.get(videoId);
          const next: DownloadState = {
            videoId,
            title: msg.title || prev?.title || parsedCache.get(videoId)?.title,
            status: "done",
            percent: 100,
            speedBps: 0,
            downloadedBytes: Number(msg.sizeBytes ?? prev?.downloadedBytes ?? 0) || 0,
            totalBytes: Number(msg.sizeBytes ?? prev?.totalBytes ?? 0) || 0,
            etaSeconds: 0,
            quality: msg.quality || prev?.quality || "720p",
            captionTrack: prev?.captionTrack ?? null,
            outputPath: typeof msg.path === "string" ? msg.path : prev?.outputPath,
            alreadyExists: true,
            message: "已在 Ear 本地库",
          };
          downloadStates.set(videoId, next);
          syncAllTabActions();
          resolve(next);
          return;
        }
        if (msg.status === "downloading") {
          const prev = downloadStates.get(videoId);
          const next: DownloadState = {
            videoId,
            title: msg.title || prev?.title || parsedCache.get(videoId)?.title,
            status: "downloading",
            percent: Number(msg.percent ?? 0) || 0,
            speedBps: Number(msg.speedBps ?? 0) || 0,
            downloadedBytes: Number(msg.downloadedBytes ?? 0) || 0,
            totalBytes: Number(msg.totalBytes ?? 0) || 0,
            etaSeconds: typeof msg.etaSeconds === "number" ? msg.etaSeconds : null,
            quality: msg.quality || prev?.quality || "720p",
            captionTrack: prev?.captionTrack ?? null,
          };
          downloadStates.set(videoId, next);
          syncAllTabActions();
          resolve(next);
          return;
        }
        // Local file was deleted or not present: clear stale library-hydrated state.
        if (downloadStates.get(videoId)?.alreadyExists) {
          downloadStates.delete(videoId);
          syncAllTabActions();
        }
        resolve(downloadStates.get(videoId) ?? null);
      },
    });
    try {
      port.postMessage({ id, type: "check", videoId });
    } catch {
      clearTimeout(timer);
      pending.delete(id);
      resolve(downloadStates.get(videoId) ?? null);
    }
  });
}

function startDownload(
  videoId: string,
  quality: string,
  captionTrack: string | null,
  title?: string,
  force = false,
) {
  const existing = downloadStates.get(videoId);
  if (existing?.status === "downloading") {
    return { ok: true, state: existing };
  }
  if (!force && existing?.status === "done" && existing.alreadyExists) {
    return { ok: true, state: existing };
  }
  const port = ensurePort();
  if (!port) {
    return { ok: false, disconnected: true, error: "Ear Native Host not connected" };
  }
  const id = nextId();
  const resolvedTitle = title?.trim() || parsedCache.get(videoId)?.title || existing?.title;
  const initial: DownloadState = {
    videoId,
    title: resolvedTitle,
    startedAt: Date.now(),
    status: "downloading",
    percent: 0,
    speedBps: 0,
    downloadedBytes: 0,
    totalBytes: 0,
    etaSeconds: null,
    quality,
    captionTrack,
    message: "Starting ear download…",
  };
  downloadStates.set(videoId, initial);
  pending.set(id, { type: "download", videoId });
  broadcastState(videoId);

  try {
    port.postMessage({
      id,
      type: "download",
      videoId,
      quality,
      captionTrack: captionTrack || undefined,
      force: force || undefined,
    });
    return { ok: true, state: initial };
  } catch {
    pending.delete(id);
    downloadStates.set(videoId, { ...initial, status: "error", message: "Failed to reach Ear CLI" });
    broadcastState(videoId);
    return { ok: false, disconnected: true, error: "Failed to reach Ear CLI" };
  }
}

ext.tabs.onUpdated.addListener((tabId: number, changeInfo: { url?: string; status?: string }, tab: { url?: string }) => {
  if (changeInfo.url || changeInfo.status === "complete") {
    // Navigation can reset tab-specific action state; always re-apply.
    iconKeys.delete(tabId);
    const tabUrl = changeInfo.url ?? tab.url;
    syncTabAction(tabId, tabUrl);
    const vid = extractYouTubeVideoId(tabUrl);
    if (vid) void checkLibraryStatus(vid);
  }
});

ext.tabs.onRemoved.addListener((tabId: number) => iconKeys.delete(tabId));

ext.tabs.onActivated.addListener(({ tabId }: { tabId: number }) => {
  ext.tabs.get(tabId, (tab: { url?: string }) => {
    if (!tab) return;
    syncTabAction(tabId, tab.url);
    const vid = extractYouTubeVideoId(tab.url);
    if (vid) void checkLibraryStatus(vid);
  });
});

// eslint-disable-next-line @typescript-eslint/no-explicit-any
ext.runtime.onMessage.addListener((msg: any, _sender: any, sendResponse: (res: unknown) => void) => {
  if (!msg || typeof msg !== "object") return false;

  if (msg.type === "cli:ping") {
    pingHost().then(sendResponse);
    return true;
  }

  if (msg.type === "video:parse") {
    parseVideo(msg.url, msg.videoId, Boolean(msg.force)).then(sendResponse);
    return true;
  }

  if (msg.type === "video:download") {
    const res = startDownload(
      msg.videoId,
      msg.quality || "720p",
      msg.captionTrack ?? null,
      typeof msg.title === "string" ? msg.title : undefined,
      Boolean(msg.force),
    );
    sendResponse(res);
    return false;
  }

  if (msg.type === "downloads:list") {
    sendResponse({ downloads: Array.from(downloadStates.values()) });
    return false;
  }

  if (msg.type === "downloads:clearFinished") {
    for (const [vid, st] of downloadStates.entries()) {
      if (st.status === "done" || st.status === "error") {
        downloadStates.delete(vid);
      }
    }
    const downloads = Array.from(downloadStates.values());
    ext.runtime.sendMessage({ type: "downloads:sync", downloads }).catch(() => {});
    syncAllTabActions();
    sendResponse({ downloads });
    return false;
  }

  if (msg.type === "video:state") {
    const vid = typeof msg.videoId === "string" ? msg.videoId : "";
    const reply = (dl: DownloadState | null) => {
      sendResponse({
        connected: cliConnected,
        version: cliVersion,
        cliIsDev,
        libraryDir: cliLibraryDir,
        parsed: vid ? parsedCache.get(vid) ?? null : null,
        download: dl,
        downloads: Array.from(downloadStates.values()),
      });
    };
    if (vid) {
      checkLibraryStatus(vid).then(reply);
      return true;
    }
    reply(null);
    return false;
  }

  return false;
});
