import { cleanup, effect, keymap, signal, untracked } from "nsh";
import type { LibraryEntry } from "../library/types";
import {
  mirrorSnapshot,
  onIncomingRemoteCommand,
  publishRemotePlaybackState,
  setMirrorNowPlaying,
} from "../mirror/service";
import { clampAndSnapPlaybackRate } from "../mirror/remote";
import { msToSeconds, type PlaybackRate } from "../player";
import { setBlockerEnabled } from "../store";
import {
  emptyStudyState,
  loadStudyState,
  nowEpochSec,
  saveStudyState,
  withProgressUpdated,
} from "../study/store";
import { settings, updateSettings } from "../ui/settings";
import type { CaptionCue, Sentence } from "../youtube/types";
import {
  clampSentenceIndex,
  cycleRate,
  evaluatePlaybackProgress,
  findSentenceIndexAtTime,
  getNextSentenceIndex,
  getPrevSentenceIndex,
  stepRate,
} from "./sentencePlayer";
import { SEEK_DELTA_SECONDS } from "./playerGlass";
import { fetchLessonCaptions } from "./videoDetailLoader";

export type VideoNode = { seek(seconds: number): void };

export type SyncedProgressNoticeData = {
  deviceName: string;
  positionSec: number;
};

const PROGRESS_SAVE_INTERVAL_MS = 5_000;
const PRESENCE_INTERVAL_MS = 5_000;

/**
 * Playback, sentence and mask state for the player page, plus its key bindings.
 * The view (VideoDetailView.tsx) only renders what this returns.
 */
export function createPlayerController(opts: {
  entry: () => LibraryEntry;
  initialPositionSec?: () => number | null;
  disabled?: () => boolean;
  onClose: () => void;
  onSeekBy?: (deltaSeconds: number) => void;
}) {
  const entry = opts.entry;
  let videoNode: VideoNode | null = null;

  const paused = signal(false);
  const muted = signal(false);
  const rate = signal<PlaybackRate>(1);
  const volume = signal(1);
  const currentTimeSec = signal(0);
  const durationSec = signal(
    entry().durationMs ? Math.round(entry().durationMs! / 1000) : 0,
  );
  const errorMsg = signal<string | null>(null);
  const syncedProgressNotice = signal<SyncedProgressNoticeData | null>(null);

  const rawCues = signal<CaptionCue[]>([]);
  const sentences = signal<Sentence[]>([]);
  const loadingSentences = signal(true);
  const activeIndex = signal(0);
  const clipEndMs = signal<number | null>(null);
  const sentencePause = signal(false);

  // Captions start masked for listening practice; rows can be revealed one by one.
  const maskAll = signal(true);
  const revealedMap = signal<Record<number, boolean>>({});

  const blockerEnabled = signal(
    untracked(() => settings().subtitleBlockerEnabled) ?? false,
  );
  const showSubtitles = signal(
    untracked(() => settings().showSubtitles) ?? true,
  );
  const showBilingual = signal(
    untracked(() => settings().showBilingualSubtitles) ?? true,
  );
  const hasSecondaryCaptions = () =>
    sentences().some((s) => Boolean(s.secondaryText && s.secondaryText.trim()));

  const currentSentence = (): Sentence | null => {
    const list = sentences();
    if (list.length === 0) return null;
    return list[clampSentenceIndex(activeIndex(), list.length)] ?? null;
  };

  let pendingSeekSec: number | null = null;
  let userInteracted = false;
  let lastProgressSaveMs = 0;
  let lastPresenceSentMs = 0;
  let lastRemoteStateSentMs = 0;
  let activeVideoId = "";

  const localDeviceInfo = () => {
    const snap = untracked(mirrorSnapshot);
    return {
      id: snap?.serverId || "desktop-local",
      name: snap?.serverName || "Desktop",
      role: snap?.role ?? ("hub" as const),
    };
  };

  const persistProgress = (force: boolean, targetVideoId?: string) => {
    const vid = targetVideoId ?? untracked(entry).videoId;
    if (!vid) return;
    const pos = untracked(currentTimeSec);
    if (!force && pos <= 0) return;
    if (pos <= 0) return;
    const nowMs = Date.now();
    if (!force && nowMs - lastProgressSaveMs < PROGRESS_SAVE_INTERVAL_MS) {
      return;
    }
    lastProgressSaveMs = nowMs;
    const dev = localDeviceInfo();
    const next = withProgressUpdated(emptyStudyState(vid), {
      positionSec: pos,
      durationSec: untracked(durationSec),
      sentenceIndex: untracked(activeIndex),
      totalSentences: untracked(sentences).length,
      deviceId: dev.id,
      deviceName: dev.name,
    });
    void saveStudyState(next);
  };

  const publishRemoteState = (force = false) => {
    const cur = untracked(entry);
    if (!cur.videoId) return;
    const nowMs = Date.now();
    if (!force && nowMs - lastRemoteStateSentMs < PRESENCE_INTERVAL_MS) return;
    lastRemoteStateSentMs = nowMs;
    const dev = localDeviceInfo();
    const dur = untracked(durationSec);
    const list = untracked(sentences);
    publishRemotePlaybackState({
      deviceId: dev.id,
      deviceName: dev.name,
      role: dev.role,
      videoId: cur.videoId,
      title: cur.title,
      isPlaying: !untracked(paused),
      positionSec: untracked(currentTimeSec),
      durationSec: dur > 0 ? dur : null,
      rate: untracked(rate),
      sentenceIndex: list.length > 0 ? untracked(activeIndex) : null,
      totalSentences: list.length > 0 ? list.length : null,
      abLoopActive: untracked(sentencePause),
      updatedAt: nowEpochSec(),
    });
  };

  const reportNowPlaying = (playing: boolean, force = false) => {
    if (!playing) {
      lastPresenceSentMs = 0;
      setMirrorNowPlaying(null);
      return;
    }
    const nowMs = Date.now();
    if (!force && nowMs - lastPresenceSentMs < PRESENCE_INTERVAL_MS) return;
    lastPresenceSentMs = nowMs;
    const cur = untracked(entry);
    if (!cur.videoId) return;
    const dev = localDeviceInfo();
    setMirrorNowPlaying({
      deviceId: dev.id,
      deviceName: dev.name,
      role: dev.role,
      videoId: cur.videoId,
      title: cur.title,
      positionSec: untracked(currentTimeSec),
      durationSec: untracked(durationSec),
      isPlaying: true,
      updatedAt: nowEpochSec(),
    });
  };

  const applyPendingSeek = (sec: number) => {
    pendingSeekSec = sec;
    currentTimeSec.set(sec);
    if (videoNode) {
      videoNode.seek(sec);
    }
    const list = untracked(sentences);
    if (list.length > 0) {
      const idx = findSentenceIndexAtTime(list, sec);
      if (idx >= 0) activeIndex.set(idx);
    }
  };

  // Load saved study progress (or honor explicit Handoff position) when video changes.
  let progressLoadSeq = 0;
  cleanup(() => {
    progressLoadSeq++;
    if (activeVideoId) {
      persistProgress(true, activeVideoId);
    }
    reportNowPlaying(false);
    publishRemotePlaybackState(null);
  });

  effect(() => {
    const cur = entry();
    if (cur.videoId === activeVideoId) return;
    if (activeVideoId) {
      persistProgress(true, activeVideoId);
      reportNowPlaying(false);
    }
    activeVideoId = cur.videoId;
    userInteracted = false;
    pendingSeekSec = null;
    lastProgressSaveMs = 0;
    lastPresenceSentMs = 0;
    syncedProgressNotice.set(null);

    const explicitStart = untracked(() => opts.initialPositionSec?.() ?? null);
    if (explicitStart != null && explicitStart > 0) {
      applyPendingSeek(explicitStart);
      return;
    }

    const seq = ++progressLoadSeq;
    void loadStudyState(cur.videoId).then((loaded) => {
      if (seq !== progressLoadSeq || userInteracted) return;
      const prog = loaded.progress;
      if (!prog || prog.positionSec <= 1) return;
      const dur = untracked(durationSec);
      const safePos = dur > 0 ? Math.min(prog.positionSec, Math.max(0, dur - 1)) : prog.positionSec;
      if (safePos <= 1) return;
      applyPendingSeek(safePos);
      const localId = untracked(mirrorSnapshot)?.serverId ?? "";
      if (prog.deviceId && prog.deviceId !== localId && prog.deviceId !== "desktop-local") {
        syncedProgressNotice.set({
          deviceName: prog.deviceName || prog.deviceId,
          positionSec: safePos,
        });
      }
    });
  });

  // Load sentences when the caption source changes (ignores metadata-only updates like videoWidth/Height).
  let loadedCaptionKey: string | null = null;
  let captionLoadSeq = 0;
  cleanup(() => {
    captionLoadSeq++;
  });
  effect(() => {
    const cur = entry();
    const key = `${cur.videoId}|${cur.captionsPath ?? ""}|${cur.secondaryCaptionsPath ?? ""}|${cur.url ?? ""}`;
    if (key === loadedCaptionKey) return;
    loadedCaptionKey = key;
    const seq = ++captionLoadSeq;
    loadingSentences.set(true);
    void fetchLessonCaptions(cur)
      .then((data) => {
        if (seq !== captionLoadSeq) return;
        rawCues.set(data.cues);
        sentences.set(data.sentences);
        const curSec = untracked(currentTimeSec);
        if (curSec > 0 && data.sentences.length > 0) {
          const idx = findSentenceIndexAtTime(data.sentences, curSec);
          if (idx >= 0) activeIndex.set(idx);
        }
      })
      .finally(() => {
        if (seq === captionLoadSeq) loadingSentences.set(false);
      });
  });

  const setVideoNode = (node: VideoNode | null) => {
    videoNode = node;
    if (node && pendingSeekSec !== null && pendingSeekSec > 0) {
      node.seek(pendingSeekSec);
    }
  };

  const onMediaLoaded = () => {
    if (pendingSeekSec !== null && pendingSeekSec > 0 && videoNode) {
      videoNode.seek(pendingSeekSec);
      pendingSeekSec = null;
    }
    if (!untracked(paused)) {
      reportNowPlaying(true, true);
    }
    publishRemoteState(true);
  };

  const togglePlay = () => {
    errorMsg.set(null);
    const next = !paused();
    paused.set(next);
    if (!next) {
      const cur = currentSentence();
      clipEndMs.set(sentencePause() && cur ? cur.endMs : null);
      reportNowPlaying(true, true);
    } else {
      persistProgress(true);
      reportNowPlaying(false);
    }
    publishRemoteState(true);
  };

  const toggleSentencePause = () => {
    const next = !sentencePause();
    sentencePause.set(next);
    const cur = currentSentence();
    clipEndMs.set(next && cur ? cur.endMs : null);
    publishRemoteState(true);
  };

  const setPlaybackRate = (nextRate: PlaybackRate) => {
    rate.set(nextRate);
    publishRemoteState(true);
  };

  const seek = (sec: number) => {
    userInteracted = true;
    pendingSeekSec = null;
    syncedProgressNotice.set(null);
    currentTimeSec.set(sec);
    videoNode?.seek(sec);
    const idx = findSentenceIndexAtTime(sentences(), sec);
    if (idx >= 0) activeIndex.set(idx);
    clipEndMs.set(null);
    if (!untracked(paused)) {
      reportNowPlaying(true, true);
    }
    publishRemoteState(true);
  };

  const seekBy = (deltaSeconds: number) => {
    const dur = durationSec();
    const rawNext = currentTimeSec() + deltaSeconds;
    const clamped =
      dur > 0 ? Math.max(0, Math.min(dur, rawNext)) : Math.max(0, rawNext);
    seek(clamped);
    opts.onSeekBy?.(deltaSeconds);
  };

  const playSentence = (s: Sentence) => {
    if (!videoNode) return;
    userInteracted = true;
    pendingSeekSec = null;
    errorMsg.set(null);
    activeIndex.set(s.index);
    clipEndMs.set(s.endMs);
    videoNode.seek(msToSeconds(s.startMs));
    paused.set(false);
    reportNowPlaying(true);
    publishRemoteState(true);
  };

  const repeatCurrent = () => {
    const cur = currentSentence();
    if (cur) {
      playSentence(cur);
    } else if (videoNode) {
      videoNode.seek(0);
      paused.set(false);
    }
  };

  const prevSentence = () => {
    const list = sentences();
    const idx = getPrevSentenceIndex(activeIndex());
    if (idx != null && list[idx]) playSentence(list[idx]!);
  };

  const nextSentence = () => {
    const list = sentences();
    if (list.length === 0) return;
    const idx = getNextSentenceIndex(activeIndex(), list.length);
    if (idx != null && list[idx]) playSentence(list[idx]!);
    else repeatCurrent();
  };

  // Space: with sentence pause on, a paused player moves to the next sentence.
  const spaceKey = () => {
    const list = sentences();
    if (list.length === 0 || !sentencePause()) {
      togglePlay();
      return;
    }
    if (activeIndex() === 0 && paused() && currentTimeSec() < 0.2) {
      playSentence(list[0]!);
    } else if (paused()) {
      nextSentence();
    } else {
      togglePlay();
    }
  };

  const toggleReveal = (index: number) => {
    const cur = revealedMap();
    revealedMap.set({ ...cur, [index]: !cur[index] });
  };

  const toggleMask = () => maskAll.set(!maskAll());
  const toggleMute = () => muted.set(!muted());

  const toggleBlocker = () => {
    const next = !blockerEnabled();
    blockerEnabled.set(next);
    setBlockerEnabled(next);
  };

  const toggleSubtitles = () => {
    const next = !showSubtitles();
    showSubtitles.set(next);
    updateSettings({ showSubtitles: next });
  };

  const toggleBilingual = () => {
    if (!hasSecondaryCaptions()) return;
    const next = !showBilingual();
    showBilingual.set(next);
    updateSettings({ showBilingualSubtitles: next });
  };

  const onProgress = (e: { currentTime: number; duration?: number }) => {
    currentTimeSec.set(e.currentTime);
    if (e.duration) durationSec.set(e.duration);
    const res = evaluatePlaybackProgress({
      currentTimeSec: e.currentTime,
      sentences: sentences(),
      paused: paused(),
      sentencePause: sentencePause(),
      clipEndMs: clipEndMs(),
      activeIndex: activeIndex(),
    });
    if (res.action === "advance") activeIndex.set(res.activeIndex);
    if (res.newClipEndMs !== undefined) clipEndMs.set(res.newClipEndMs);
    if (res.action === "pause") {
      paused.set(true);
      persistProgress(true);
      reportNowPlaying(false);
      publishRemoteState(true);
    } else if (!paused()) {
      persistProgress(false);
      reportNowPlaying(true);
      publishRemoteState(res.action === "advance");
    }
  };

  const onEnd = () => {
    paused.set(true);
    clipEndMs.set(null);
    persistProgress(true);
    reportNowPlaying(false);
    publishRemoteState(true);
  };

  const unsubRemote = onIncomingRemoteCommand((cmd) => {
    if (cmd.fromDeviceId && cmd.fromDeviceId === localDeviceInfo().id) return;
    switch (cmd.action) {
      case "play":
        if (untracked(paused)) togglePlay();
        break;
      case "pause":
        if (!untracked(paused)) togglePlay();
        break;
      case "togglePlay":
        togglePlay();
        break;
      case "seek":
        if (typeof cmd.positionSec === "number" && Number.isFinite(cmd.positionSec)) {
          seek(Math.max(0, cmd.positionSec));
        }
        break;
      case "nextSentence":
        nextSentence();
        break;
      case "prevSentence":
        prevSentence();
        break;
      case "setRate":
        if (typeof cmd.rate === "number" && Number.isFinite(cmd.rate)) {
          setPlaybackRate(clampAndSnapPlaybackRate(cmd.rate));
        }
        break;
      case "toggleABLoop":
        toggleSentencePause();
        break;
      case "openVideo":
        break;
    }
  });
  cleanup(unsubRemote);

  const dismissSyncedProgressNotice = () => syncedProgressNotice.set(null);

  const guard = (fn: () => void) => () => {
    if (opts.disabled?.()) return;
    fn();
  };

  keymap.bind(
    {
      escape: guard(opts.onClose),
      left: guard(prevSentence),
      right: guard(nextSentence),
      "shift+left": guard(() => seekBy(-SEEK_DELTA_SECONDS)),
      "shift+right": guard(() => seekBy(SEEK_DELTA_SECONDS)),
      j: guard(() => seekBy(-SEEK_DELTA_SECONDS)),
      l: guard(() => seekBy(SEEK_DELTA_SECONDS)),
      r: guard(repeatCurrent),
      space: guard(spaceKey),
      m: guard(toggleMask),
      b: guard(toggleBilingual),
      "shift+b": guard(toggleBlocker),
      c: guard(toggleSubtitles),
      "[": guard(() => setPlaybackRate(stepRate(rate(), -1))),
      "]": guard(() => setPlaybackRate(stepRate(rate(), 1))),
      "0": guard(() => setPlaybackRate(1)),
      up: guard(() => volume.set(Math.min(1, Math.round((volume() + 0.1) * 10) / 10))),
      down: guard(() => volume.set(Math.max(0, Math.round((volume() - 0.1) * 10) / 10))),
    },
    { when: "notEditing" },
  );

  return {
    paused,
    muted,
    rate,
    volume,
    currentTimeSec,
    durationSec,
    errorMsg,
    syncedProgressNotice,
    dismissSyncedProgressNotice,
    rawCues,
    sentences,
    loadingSentences,
    activeIndex,
    sentencePause,
    maskAll,
    revealedMap,
    blockerEnabled,
    showSubtitles,
    showBilingual,
    hasSecondaryCaptions,
    setVideoNode,
    onMediaLoaded,
    togglePlay,
    toggleMute,
    toggleSentencePause,
    seek,
    seekBy,
    playSentence,
    repeatCurrent,
    prevSentence,
    nextSentence,
    toggleReveal,
    toggleMask,
    toggleBlocker,
    toggleSubtitles,
    toggleBilingual,
    cycleRate: () => setPlaybackRate(cycleRate(rate())),
    onProgress,
    onEnd,
  };
}

export type PlayerController = ReturnType<typeof createPlayerController>;
