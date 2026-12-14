import { cleanup, effect, keymap, signal, untracked } from "nsh";
import type { LibraryEntry } from "../library/types";
import { msToSeconds, type PlaybackRate } from "../player";
import { setBlockerEnabled } from "../store";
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

/**
 * Playback, sentence and mask state for the player page, plus its key bindings.
 * The view (VideoDetailView.tsx) only renders what this returns.
 */
export function createPlayerController(opts: {
  entry: () => LibraryEntry;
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
      })
      .finally(() => {
        if (seq === captionLoadSeq) loadingSentences.set(false);
      });
  });

  const setVideoNode = (node: VideoNode | null) => {
    videoNode = node;
  };

  const togglePlay = () => {
    errorMsg.set(null);
    const next = !paused();
    paused.set(next);
    if (!next) {
      const cur = currentSentence();
      clipEndMs.set(sentencePause() && cur ? cur.endMs : null);
    }
  };

  const toggleSentencePause = () => {
    const next = !sentencePause();
    sentencePause.set(next);
    const cur = currentSentence();
    clipEndMs.set(next && cur ? cur.endMs : null);
  };

  const seek = (sec: number) => {
    currentTimeSec.set(sec);
    videoNode?.seek(sec);
    const idx = findSentenceIndexAtTime(sentences(), sec);
    if (idx >= 0) activeIndex.set(idx);
    clipEndMs.set(null);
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
    errorMsg.set(null);
    activeIndex.set(s.index);
    clipEndMs.set(s.endMs);
    videoNode.seek(msToSeconds(s.startMs));
    paused.set(false);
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
    if (res.action === "pause") paused.set(true);
    if (res.action === "advance") activeIndex.set(res.activeIndex);
    if (res.newClipEndMs !== undefined) clipEndMs.set(res.newClipEndMs);
  };

  const onEnd = () => {
    paused.set(true);
    clipEndMs.set(null);
  };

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
      "[": guard(() => rate.set(stepRate(rate(), -1))),
      "]": guard(() => rate.set(stepRate(rate(), 1))),
      "0": guard(() => rate.set(1)),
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
    cycleRate: () => rate.set(cycleRate(rate())),
    onProgress,
    onEnd,
  };
}

export type PlayerController = ReturnType<typeof createPlayerController>;
