import { signal } from "nsh";
import type { UpdateProgress } from "nsh/updater";
import { formatSpeed } from "./library/download";
import { formatBytes } from "./youtube/parse";

export type SpeedSample = { at: number; received: number };

/** How long a sample must span before a per-second rate is shown. */
export const UPDATE_SPEED_WINDOW_MS = 1000;

export const globalUpdateReceived = signal(0);
export const globalUpdateTotal = signal<number | null>(null);
export const globalUpdateSpeedBps = signal(0);

let speedSamples: SpeedSample[] = [];

export function resetUpdateTransfer(): void {
  speedSamples = [];
  globalUpdateReceived.set(0);
  globalUpdateTotal.set(null);
  globalUpdateSpeedBps.set(0);
}

/** Store one download callback and refresh the rolling per-second rate. */
export function recordUpdateTransfer(
  progress: UpdateProgress,
  now = Date.now(),
): void {
  const received = Math.max(0, progress.received);
  const total =
    typeof progress.total === "number" && progress.total > 0
      ? progress.total
      : null;
  const step = advanceUpdateSpeed(speedSamples, now, received);
  speedSamples = step.samples;
  globalUpdateReceived.set(received);
  globalUpdateTotal.set(total);
  globalUpdateSpeedBps.set(step.speedBps);
}

function byteLabel(bytes: number): string {
  if (bytes === 0) return "0 KB";
  return formatBytes(bytes);
}

/** Version subtitle, with the manifest package size when the check reported one. */
export function formatUpdateVersionLine(
  currentVersion: string,
  latestVersion: string,
  sizeBytes: number | null | undefined,
): string {
  const base = `当前版本 v${currentVersion} → v${latestVersion}`;
  const size = formatBytes(sizeBytes);
  return size ? `${base} · ${size}` : base;
}

/**
 * Download caption: "12.4 MB / 48.0 MB · 3.2 MB/s".
 * Speed is omitted at 0. Without a total, only bytes received are shown.
 */
export function formatUpdateTransferLine(
  received: number,
  total: number | null | undefined,
  speedBps: number,
): string {
  const done = byteLabel(Math.max(0, received));
  const all =
    typeof total === "number" && total > 0 ? formatBytes(total) : "";
  const size = done && all ? `${done} / ${all}` : done || all;
  const speed = formatSpeed(speedBps);
  if (size && speed) return `${size} · ${speed}`;
  return size;
}

/**
 * Per-second rate from bytes received. Stays 0 until samples cover a full
 * second, and 0 again if the counter moves backwards.
 */
export function advanceUpdateSpeed(
  samples: SpeedSample[],
  now: number,
  received: number,
): { samples: SpeedSample[]; speedBps: number } {
  const next = samples.concat({ at: now, received });
  const cutoff = now - UPDATE_SPEED_WINDOW_MS;
  let anchor = 0;
  for (let i = 0; i < next.length; i++) {
    if (next[i].at <= cutoff) anchor = i;
  }
  const trimmed = next.slice(anchor);
  const oldest = trimmed[0];
  const dt = oldest ? now - oldest.at : 0;
  if (!oldest || dt < UPDATE_SPEED_WINDOW_MS || received < oldest.received) {
    return { samples: trimmed, speedBps: 0 };
  }
  return {
    samples: trimmed,
    speedBps: ((received - oldest.received) * 1000) / dt,
  };
}
