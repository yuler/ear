import type { Sentence } from "../youtube/types";

/** Threshold below which SentenceList renders all rows directly without windowing. */
export const WINDOW_THRESHOLD = 60;
/** Extra rows rendered above and below the visible viewport for smooth scrolling. */
export const DEFAULT_OVERSCAN = 12;
/** Vertical gap between rows (matches `gap-1` = 4px). */
const ROW_GAP_PX = 4;

/**
 * Downsample sentence start timestamps to at most `maxTicks` distinct percentage positions
 * along the seek bar so long videos (1,000+ sentences) don't mount thousands of 1px views.
 */
export function sampleSeekBarTicks(
  sentences: readonly Sentence[],
  durationSec: number,
  maxTicks = 120,
): number[] {
  if (sentences.length === 0 || !Number.isFinite(durationSec) || durationSec <= 0) {
    return [];
  }
  const minGapPct = 100 / Math.max(1, maxTicks);
  const ticks: number[] = [];
  let lastPct = -minGapPct;
  for (let i = 0; i < sentences.length; i++) {
    const pct = Math.min(
      100,
      Math.max(0, (sentences[i]!.startMs / 1000 / durationSec) * 100),
    );
    if (pct - lastPct < minGapPct) continue;
    lastPct = pct;
    ticks.push(pct);
  }
  return ticks;
}

/** Rough row height estimate (including gap) used for off-screen virtual spacers. */
export function estimateSentenceRowHeight(sentence: Sentence): number {
  const len = sentence.text.length;
  const contentH = len <= 52 ? 40 : len <= 108 ? 60 : len <= 170 ? 80 : 100;
  return contentH + ROW_GAP_PX;
}

export interface SentenceWindowResult {
  start: number;
  end: number;
  topSpacerHeight: number;
  bottomSpacerHeight: number;
  totalHeight: number;
  /** Estimated top Y coordinate of a given sentence index. */
  offsetForIndex: (index: number) => number;
}

/**
 * Compute the visible slice `[start, end)` of sentences for a scrollable viewport,
 * keeping top and bottom spacers so scroll position and auto-scroll remain accurate.
 */
export function computeSentenceWindow(opts: {
  sentences: readonly Sentence[];
  scrollOffsetY: number;
  viewportHeight: number;
  overscan?: number;
}): SentenceWindowResult {
  const { sentences } = opts;
  const n = sentences.length;
  if (n === 0) {
    return {
      start: 0,
      end: 0,
      topSpacerHeight: 0,
      bottomSpacerHeight: 0,
      totalHeight: 0,
      offsetForIndex: () => 0,
    };
  }

  const offsets = new Float64Array(n + 1);
  for (let i = 0; i < n; i++) {
    offsets[i + 1] = offsets[i]! + estimateSentenceRowHeight(sentences[i]!);
  }
  const totalHeight = offsets[n]!;
  const offsetForIndex = (idx: number) => {
    if (idx <= 0) return 0;
    if (idx >= n) return totalHeight;
    return offsets[idx]!;
  };

  if (n <= WINDOW_THRESHOLD) {
    return {
      start: 0,
      end: n,
      topSpacerHeight: 0,
      bottomSpacerHeight: 0,
      totalHeight,
      offsetForIndex,
    };
  }

  const overscan = opts.overscan ?? DEFAULT_OVERSCAN;
  const scrollY = Math.max(0, opts.scrollOffsetY);
  const viewH = Math.max(200, opts.viewportHeight || 420);
  const viewBottom = scrollY + viewH;

  // Binary search first index whose bottom > scrollY
  let lo = 0;
  let hi = n - 1;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if (offsets[mid + 1]! <= scrollY) lo = mid + 1;
    else hi = mid;
  }
  const firstVisible = lo;

  // Scan forward to find first index whose top >= viewBottom
  let lastVisible = firstVisible;
  while (lastVisible < n && offsets[lastVisible]! < viewBottom) {
    lastVisible++;
  }

  const start = Math.max(0, firstVisible - overscan);
  const end = Math.min(n, lastVisible + overscan);

  return {
    start,
    end,
    topSpacerHeight: offsets[start]!,
    bottomSpacerHeight: Math.max(0, totalHeight - offsets[end]!),
    totalHeight,
    offsetForIndex,
  };
}
