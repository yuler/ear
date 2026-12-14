import type { CaptionCue, Difficulty, Sentence } from "./types";

/** Spec WPM bands: i-1 (<145), i+1 (145–180), Hard (>180). */
export function difficultyFromWpm(wpm: number): Difficulty {
  if (wpm < 145) return "i-1";
  if (wpm <= 180) return "i+1";
  return "Hard";
}

function isCjk(text: string): boolean {
  return /[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]/u.test(text);
}

export function countWords(text: string): number {
  if (isCjk(text)) {
    return text.replace(/[\s.,!?;:()[\]{}"'，。！？；：、（）「」]/g, "").length;
  }
  const parts = text
    .trim()
    .split(/\s+/)
    .filter((w) => w.length > 0);
  return parts.length;
}

type Json3Seg = { utf8?: string };
type Json3Event = {
  tStartMs?: number;
  dDurationMs?: number;
  segs?: Json3Seg[];
};

/**
 * Parse YouTube timedtext json3 into cues (one event → one cue).
 * Ignores events with no text segs (e.g. silence markers).
 */
export function cuesFromJson3(data: unknown): CaptionCue[] {
  const root = data as { events?: Json3Event[] };
  const events = root?.events ?? [];
  const cues: CaptionCue[] = [];
  for (const ev of events) {
    if (!ev.segs || ev.segs.length === 0) continue;
    const text = ev.segs
      .map((s) => s.utf8 ?? "")
      .join("")
      .replace(/\n/g, " ")
      .replace(/\s+/g, " ")
      .trim();
    if (!text) continue;
    const startMs = ev.tStartMs ?? 0;
    const endMs = startMs + (ev.dDurationMs ?? 0);
    cues.push({ startMs, endMs, text });
  }
  return cues;
}

function joinSecondaryParts(parts: readonly string[]): string {
  let out = "";
  let prev = "";
  for (const raw of parts) {
    const piece = raw.trim();
    if (!piece || piece === prev) continue;
    if (!out) {
      out = piece;
    } else {
      const sep = isCjk(out[out.length - 1] ?? "") && isCjk(piece[0] ?? "") ? "" : " ";
      out = `${out}${sep}${piece}`;
    }
    prev = piece;
  }
  return out;
}

/**
 * Primary-anchored time-overlap alignment:
 * Each secondary cue is assigned to the primary sentence with the largest positive overlap
 * (tie-breaking to earliest), and also attached to any additional sentence where it covers
 * at least 40% of that sentence's duration (and ≥250ms, or sentence ≤500ms) so long secondary
 * cues spanning two short primary sentences still appear on both without boundary bleed.
 * Must stay identical to iOS `CaptionPlayback.alignSecondaryCues(_:to:)`.
 */
export function alignSecondaryCuesToSentences(
  sentences: readonly Sentence[],
  secondaryCues: readonly CaptionCue[],
): Sentence[] {
  if (sentences.length === 0 || secondaryCues.length === 0) {
    return [...sentences];
  }
  const buckets: string[][] = sentences.map(() => []);

  for (const cue of secondaryCues) {
    const text = cue.text.trim();
    if (!text) continue;
    const cStart = cue.startMs;
    const cEnd = Math.max(cue.endMs, cue.startMs);

    if (cEnd <= cStart) {
      for (let i = 0; i < sentences.length; i++) {
        const s = sentences[i]!;
        if (cStart >= s.startMs && cStart <= s.endMs) {
          buckets[i]!.push(text);
          break;
        }
      }
      continue;
    }

    let bestIdx = -1;
    let bestOverlap = 0;
    const overlaps: number[] = new Array(sentences.length).fill(0);

    for (let i = 0; i < sentences.length; i++) {
      const s = sentences[i]!;
      const ov = Math.min(s.endMs, cEnd) - Math.max(s.startMs, cStart);
      if (ov > 0) {
        overlaps[i] = ov;
        if (ov > bestOverlap) {
          bestOverlap = ov;
          bestIdx = i;
        }
      }
    }

    if (bestIdx < 0) continue;
    buckets[bestIdx]!.push(text);

    for (let i = 0; i < sentences.length; i++) {
      if (i === bestIdx) continue;
      const ov = overlaps[i]!;
      if (ov <= 0) continue;
      const s = sentences[i]!;
      const sDur = Math.max(s.endMs - s.startMs, 1);
      if (ov >= sDur * 0.4 && (ov >= 250 || sDur <= 500)) {
        buckets[i]!.push(text);
      }
    }
  }

  return sentences.map((s, idx) => {
    const joined = joinSecondaryParts(buckets[idx]!);
    return joined ? { ...s, secondaryText: joined } : { ...s, secondaryText: null };
  });
}

/**
 * Map raw caption cues 1:1 into player sentences without merging, splitting, or padding.
 * Only empty/whitespace-only cues are filtered out.
 * When `secondaryCues` are provided, aligns them onto the primary sentences by time overlap.
 */
export function sentencesFromCues(
  cues: readonly CaptionCue[],
  secondaryCues?: readonly CaptionCue[],
): Sentence[] {
  const sentences: Sentence[] = [];
  for (const cue of cues) {
    const text = cue.text.trim();
    if (!text) continue;
    const wordCount = countWords(text);
    const durationMs = Math.max(cue.endMs - cue.startMs, 1);
    const wpm = (wordCount * 60_000) / durationMs;
    sentences.push({
      index: sentences.length,
      startMs: cue.startMs,
      endMs: cue.endMs,
      text,
      wordCount,
      wpm: Math.round(wpm),
      difficulty: difficultyFromWpm(wpm),
    });
  }
  if (secondaryCues && secondaryCues.length > 0) {
    return alignSecondaryCuesToSentences(sentences, secondaryCues);
  }
  return sentences;
}
