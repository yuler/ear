import { signal, untracked, type ViewStyle } from "nsh";
import type { SeekBurstState } from "./VideoStageCenterControls";

/** Native Liquid Glass style on macOS 26+ (falls back to Tailwind backdrop-blur on older OS). */
export const GLASS_INTERACTIVE_STYLE: ViewStyle = {
  glassEffect: "regular interactive",
};

export const GLASS_REGULAR_STYLE: ViewStyle = {
  glassEffect: "regular",
};

/** Circular Liquid Glass button (top back button, center transport controls). */
export const GLASS_CIRCLE_CLASS =
  "items-center justify-center rounded-full border border-white/20 bg-black/35 shadow-lg backdrop-blur-md transition hover:bg-white/15 active:scale-95";

/** Capsule Liquid Glass container (top-right layout + subtitles controls). */
export const GLASS_CAPSULE_CLASS =
  "flex-row items-center rounded-full border border-white/20 bg-black/35 shadow-lg backdrop-blur-md";

/** Bottom-bar Liquid Glass pill button (neutral surface; active state highlights icon/text in brand). */
export const GLASS_PILL_CLASS =
  "h-7 min-w-7 flex-row items-center justify-center gap-1 rounded-full border border-white/15 bg-black/30 px-2 backdrop-blur-md transition hover:bg-white/15 active:scale-95 active:bg-white/20";

/** Text tone inside a bottom-bar Liquid Glass pill, matching the top-right capsule brand highlight. */
export function glassControlTextClass(
  active: boolean,
  inactiveClass = "text-white/85",
): string {
  return active ? "text-brand" : inactiveClass;
}

export const SEEK_DELTA_SECONDS = 10;

export type StageClickZone = "backward" | "center" | "forward";

/**
 * Splits the video stage horizontally into left / center / right zones for double-click actions,
 * matching iOS `PlayerGestureMath.doubleTapZone` (34% / 32% / 34%).
 */
export function resolveStageClickZone(
  x: number,
  width: number,
): StageClickZone {
  if (width <= 0) return "center";
  const ratio = x / width;
  if (ratio < 0.34) return "backward";
  if (ratio > 0.66) return "forward";
  return "center";
}

/**
 * Coordinates single-click play/pause, double-click left/right ±10s seek,
 * double-click center subtitle-panel toggle, and the floating seek-burst HUD.
 */
export function createStageInteraction(opts: {
  getWidth: () => number;
  onRevealControls: () => void;
  onTogglePlay: () => void;
  onSeekBy: (deltaSeconds: number) => void;
  onToggleSubtitles: () => void;
}) {
  const seekBurst = signal<SeekBurstState | null>(null);
  let seekBurstTimer: ReturnType<typeof setTimeout> | null = null;
  let singleClickTimer: ReturnType<typeof setTimeout> | null = null;
  let lastClickAt = 0;
  let lastClickZone: StageClickZone | null = null;

  const triggerSeekBurstHud = (deltaSeconds: number) => {
    const isForward = deltaSeconds >= 0;
    const step = Math.round(Math.abs(deltaSeconds));
    const cur = untracked(seekBurst);
    if (cur && cur.isForward === isForward) {
      seekBurst.set({
        isForward,
        totalSeconds: cur.totalSeconds + step,
        pulseId: cur.pulseId + 1,
      });
    } else {
      seekBurst.set({ isForward, totalSeconds: step, pulseId: 1 });
    }
    if (seekBurstTimer) clearTimeout(seekBurstTimer);
    seekBurstTimer = setTimeout(() => {
      seekBurst.set(null);
      seekBurstTimer = null;
    }, 780);
  };

  const handlePress = (e?: { position?: { x: number } }) => {
    opts.onRevealControls();
    const x = e?.position?.x;
    const zone: StageClickZone =
      typeof x === "number"
        ? resolveStageClickZone(x, opts.getWidth())
        : "center";
    const now = Date.now();
    const isDouble = now - lastClickAt <= 280 && lastClickZone === zone;

    if (isDouble) {
      if (singleClickTimer) {
        clearTimeout(singleClickTimer);
        singleClickTimer = null;
      }
      lastClickAt = 0;
      lastClickZone = null;
      if (zone === "backward") {
        opts.onSeekBy(-SEEK_DELTA_SECONDS);
      } else if (zone === "forward") {
        opts.onSeekBy(SEEK_DELTA_SECONDS);
      } else {
        opts.onToggleSubtitles();
      }
      return;
    }

    lastClickAt = now;
    lastClickZone = zone;
    if (singleClickTimer) clearTimeout(singleClickTimer);
    singleClickTimer = setTimeout(() => {
      singleClickTimer = null;
      opts.onTogglePlay();
    }, 220);
  };

  const dispose = () => {
    if (seekBurstTimer) {
      clearTimeout(seekBurstTimer);
      seekBurstTimer = null;
    }
    if (singleClickTimer) {
      clearTimeout(singleClickTimer);
      singleClickTimer = null;
    }
  };

  return { seekBurst, triggerSeekBurstHud, handlePress, dispose };
}

/** YouTube-style player controls hover/idle auto-hide state (2.4s idle while playing). */
export function createControlsHoverState() {
  const videoHovered = signal(false);
  const controlsHovered = signal(false);
  let idleTimer: ReturnType<typeof setTimeout> | null = null;

  const clearTimer = () => {
    if (idleTimer) {
      clearTimeout(idleTimer);
      idleTimer = null;
    }
  };

  const scheduleHide = () => {
    clearTimer();
    idleTimer = setTimeout(() => {
      if (!untracked(controlsHovered)) videoHovered.set(false);
    }, 2400);
  };

  const reveal = () => {
    videoHovered.set(true);
    if (!untracked(controlsHovered)) scheduleHide();
  };

  const onControlsEnter = () => {
    clearTimer();
    controlsHovered.set(true);
    videoHovered.set(true);
  };

  const onControlsLeave = () => {
    controlsHovered.set(false);
    scheduleHide();
  };

  const onStageLeave = () => {
    clearTimer();
    videoHovered.set(false);
    controlsHovered.set(false);
  };

  const hovered = () => videoHovered() || controlsHovered();

  return {
    hovered,
    reveal,
    onControlsEnter,
    onControlsLeave,
    onStageLeave,
    dispose: clearTimer,
  };
}
