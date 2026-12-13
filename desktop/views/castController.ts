import { effect, signal, untracked } from "nsh";
import {
  castPause,
  castPlay,
  castSeek,
  castSetMute,
  castState,
  discoverCastDevices,
  startCasting,
  stopCasting,
  type CastDevice,
} from "../cast/service";
import type { LibraryEntry } from "../library/types";
import { msToSeconds } from "../player";
import type { Sentence } from "../youtube/types";
import { findSentenceIndexAtTime } from "./sentencePlayer";

export interface LocalPlayerAdapter {
  paused: { (): boolean; set(v: boolean): void };
  muted: { (): boolean; set(v: boolean): void };
  currentTimeSec: { (): number; set(v: number): void };
  durationSec: { (): number; set(v: number): void };
  activeIndex: { (): number; set(v: number): void };
  sentences: () => Sentence[];
  togglePlay: () => void;
  toggleMute: () => void;
  seek: (sec: number) => void;
  playSentence: (s: Sentence) => void;
  prevSentence: () => void;
  nextSentence: () => void;
}

/**
 * Bridges Desktop `VideoDetailView` with the DLNA cast daemon:
 * - Only allows casting locally downloaded `.mp4` videos.
 * - Pauses local playback and resumes from `currentTimeSec` on cast start.
 * - Syncs TV playback position into `currentTimeSec` & `activeIndex` so subtitles follow live.
 * - Keeps casting connected when switching to another downloaded video.
 * - Writes TV position back to the local player on disconnect.
 */
export function createCastBridge(opts: {
  entry: () => LibraryEntry;
  audioOnly: () => boolean;
  ctl: LocalPlayerAdapter;
}) {
  const pickerOpen = signal(false);

  const canCast = () =>
    !opts.audioOnly() && Boolean(opts.entry().videoPath?.trim());

  const isCasting = () => castState().connected;

  // Sync TV position & duration into the subtitle/progress signals while casting.
  effect(() => {
    const st = castState();
    if (!st.connected) return;
    opts.ctl.currentTimeSec.set(st.positionSec);
    if (st.durationSec > 0 && untracked(opts.ctl.durationSec) <= 0) {
      opts.ctl.durationSec.set(st.durationSec);
    }
    const idx = findSentenceIndexAtTime(
      untracked(opts.ctl.sentences),
      st.positionSec,
    );
    if (idx >= 0) {
      opts.ctl.activeIndex.set(idx);
    }
  });

  // Stay connected when switching to another downloaded video while casting.
  let lastCastVideoId: string | null = null;
  effect(() => {
    const cur = opts.entry();
    const st = untracked(castState);
    if (!st.connected || !st.device) {
      lastCastVideoId = null;
      return;
    }
    if (cur.videoId === st.videoId || cur.videoId === lastCastVideoId) return;
    if (!cur.videoPath || opts.audioOnly()) {
      disconnect();
      return;
    }
    lastCastVideoId = cur.videoId;
    opts.ctl.paused.set(true);
    startCasting({
      device: st.device,
      videoPath: cur.videoPath,
      captionsPath: cur.captionsPath,
      videoId: cur.videoId,
      title: cur.title,
      startSec: 0,
    });
  });

  const openPicker = () => {
    pickerOpen.set(true);
    discoverCastDevices();
  };

  const closePicker = () => {
    pickerOpen.set(false);
  };

  const selectDevice = (device: CastDevice) => {
    const cur = untracked(opts.entry);
    if (!cur.videoPath) return;
    const resumeSec = untracked(opts.ctl.currentTimeSec);
    opts.ctl.paused.set(true);
    lastCastVideoId = cur.videoId;
    pickerOpen.set(false);
    startCasting({
      device,
      videoPath: cur.videoPath,
      captionsPath: cur.captionsPath,
      videoId: cur.videoId,
      title: cur.title,
      startSec: resumeSec,
    });
  };

  const disconnect = () => {
    const lastPos = untracked(castState).positionSec;
    stopCasting();
    lastCastVideoId = null;
    if (lastPos > 0) {
      opts.ctl.seek(lastPos);
    }
    opts.ctl.paused.set(true);
  };

  const paused = () =>
    isCasting()
      ? castState().transportState !== "PLAYING"
      : opts.ctl.paused();

  const muted = () =>
    isCasting() ? castState().muted : opts.ctl.muted();

  const togglePlay = () => {
    if (!isCasting()) {
      opts.ctl.togglePlay();
      return;
    }
    if (castState().transportState === "PLAYING") {
      castPause();
    } else {
      castPlay();
    }
  };

  const toggleMute = () => {
    if (!isCasting()) {
      opts.ctl.toggleMute();
      return;
    }
    castSetMute(!castState().muted);
  };

  const seek = (sec: number) => {
    if (!isCasting()) {
      opts.ctl.seek(sec);
      return;
    }
    castSeek(sec);
    opts.ctl.currentTimeSec.set(sec);
    const idx = findSentenceIndexAtTime(opts.ctl.sentences(), sec);
    if (idx >= 0) opts.ctl.activeIndex.set(idx);
  };

  const playSentence = (s: Sentence) => {
    if (!isCasting()) {
      opts.ctl.playSentence(s);
      return;
    }
    opts.ctl.activeIndex.set(s.index);
    const sec = msToSeconds(s.startMs);
    castSeek(sec);
    if (castState().transportState !== "PLAYING") {
      castPlay();
    }
  };

  const jumpRelative = (delta: -1 | 1) => {
    if (!isCasting()) {
      if (delta < 0) opts.ctl.prevSentence();
      else opts.ctl.nextSentence();
      return;
    }
    const list = opts.ctl.sentences();
    if (list.length === 0) return;
    const nextIdx = Math.max(
      0,
      Math.min(list.length - 1, opts.ctl.activeIndex() + delta),
    );
    const target = list[nextIdx];
    if (target) playSentence(target);
  };

  return {
    pickerOpen,
    canCast,
    isCasting,
    openPicker,
    closePicker,
    selectDevice,
    disconnect,
    paused,
    muted,
    togglePlay,
    toggleMute,
    seek,
    playSentence,
    prevSentence: () => jumpRelative(-1),
    nextSentence: () => jumpRelative(1),
  };
}
