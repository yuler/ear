import { ext } from "../shared/browser";
import {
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
let seq = 0;

function isExtensionDev(): boolean {
  const version = ext.runtime.getManifest?.()?.version || "0.0.0";
  return version === "0.0.0";
}

interface PendingRequest {
  type: "ping" | "parse" | "download";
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

function broadcastState(videoId: string) {
  const state = downloadStates.get(videoId);
  if (!state) return;
  ext.runtime.sendMessage({ type: "download:update", state }).catch(() => {});
  ext.tabs.query({ url: ["https://www.youtube.com/*", "https://m.youtube.com/*"] }, (tabs: Array<{ id?: number; url?: string }>) => {
    for (const tab of tabs || []) {
      if (tab.id != null && extractYouTubeVideoId(tab.url) === videoId) {
        ext.tabs.sendMessage(tab.id, { type: "download:update", state }).catch(() => {});
        syncTabAction(tab.id, tab.url);
      }
    }
  });
}

function setIdleBadge(tabId: number) {
  if (isExtensionDev()) {
    ext.action.setBadgeBackgroundColor({ tabId, color: "#f59e0b" }).catch?.(() => {});
    ext.action.setBadgeText({ tabId, text: "DEV" }).catch?.(() => {});
  } else {
    ext.action.setBadgeText({ tabId, text: "" }).catch?.(() => {});
  }
}

function syncTabAction(tabId: number, url?: string) {
  const videoId = extractYouTubeVideoId(url);
  if (!videoId) {
    ext.action.setIcon({ tabId, path: MUTED_ICONS }).catch?.(() => {});
    setIdleBadge(tabId);
    return;
  }

  ext.action.setIcon({ tabId, path: ACTIVE_ICONS }).catch?.(() => {});
  const dl = downloadStates.get(videoId);
  if (dl?.status === "downloading") {
    ext.action.setBadgeBackgroundColor({ tabId, color: "#3b82f6" }).catch?.(() => {});
    ext.action.setBadgeTextColor?.({ tabId, color: "#ffffff" })?.catch?.(() => {});
    ext.action.setBadgeText({ tabId, text: `${Math.round(dl.percent)}` }).catch?.(() => {});
  } else if (dl?.status === "done") {
    ext.action.setBadgeBackgroundColor({ tabId, color: "#3f7a52" }).catch?.(() => {});
    ext.action.setBadgeText({ tabId, text: "✓" }).catch?.(() => {});
  } else if (dl?.status === "error") {
    ext.action.setBadgeBackgroundColor({ tabId, color: "#b4473a" }).catch?.(() => {});
    ext.action.setBadgeText({ tabId, text: "!" }).catch?.(() => {});
  } else {
    setIdleBadge(tabId);
  }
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
      if (req?.resolve) {
        req.resolve({ connected: true, version: cliVersion, isDev: cliIsDev, libraryDir: msg.libraryDir ?? null });
        pending.delete(reqId);
      }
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
        downloadStates.set(req.videoId, {
          ...prev,
          status: "done",
          percent: 100,
          speedBps: 0,
          etaSeconds: 0,
          outputPath: typeof msg.path === "string" ? msg.path : prev.outputPath,
          message: "Saved to Ear library",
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

function parseVideo(url: string, videoId: string): Promise<{ ok: boolean; video?: ParsedVideo; error?: string; disconnected?: boolean }> {
  const cached = parsedCache.get(videoId);
  if (cached) return Promise.resolve({ ok: true, video: cached });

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

function startDownload(videoId: string, quality: string, captionTrack: string | null) {
  const existing = downloadStates.get(videoId);
  if (existing?.status === "downloading") {
    return { ok: true, state: existing };
  }
  const port = ensurePort();
  if (!port) {
    return { ok: false, disconnected: true, error: "Ear Native Host not connected" };
  }
  const id = nextId();
  const initial: DownloadState = {
    videoId,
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
    syncTabAction(tabId, changeInfo.url ?? tab.url);
  }
});

ext.tabs.onActivated.addListener(({ tabId }: { tabId: number }) => {
  ext.tabs.get(tabId, (tab: { url?: string }) => {
    if (tab) syncTabAction(tabId, tab.url);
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
    parseVideo(msg.url, msg.videoId).then(sendResponse);
    return true;
  }

  if (msg.type === "video:download") {
    const res = startDownload(msg.videoId, msg.quality || "720p", msg.captionTrack ?? null);
    sendResponse(res);
    return false;
  }

  if (msg.type === "video:state") {
    sendResponse({
      connected: cliConnected,
      version: cliVersion,
      cliIsDev,
      parsed: msg.videoId ? parsedCache.get(msg.videoId) ?? null : null,
      download: msg.videoId ? downloadStates.get(msg.videoId) ?? null : null,
    });
    return false;
  }

  return false;
});
