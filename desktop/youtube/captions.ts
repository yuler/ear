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

/**
 * Map raw caption cues 1:1 into player sentences without merging, splitting, or padding.
 * Only empty/whitespace-only cues are filtered out.
 */
export function sentencesFromCues(cues: readonly CaptionCue[]): Sentence[] {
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
  return sentences;
}
