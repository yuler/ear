import { expect, test } from "nsh/test";
import { normalizeSettings } from "../store";
import type { Sentence } from "../youtube/types";
import { computePlayerLayout } from "./playerLayout";
import {
  computeSentenceWindow,
  sampleSeekBarTicks,
  WINDOW_THRESHOLD,
} from "./sentenceWindow";

function makeSentences(count: number, stepMs = 2000): Sentence[] {
  const list: Sentence[] = [];
  for (let i = 0; i < count; i++) {
    list.push({
      index: i,
      startMs: i * stepMs,
      endMs: (i + 1) * stepMs,
      text: `Sample sentence number ${i + 1} for performance testing.`,
      wordCount: 8,
      wpm: 140,
      difficulty: "i-1",
    });
  }
  return list;
}

test("sampleSeekBarTicks caps dense long-video ticks to maxTicks", () => {
  const sentences = makeSentences(1500, 1500);
  const durationSec = (1500 * 1500) / 1000;
  const ticks = sampleSeekBarTicks(sentences, durationSec, 120);
  expect(ticks.length).toBeGreaterThan(0);
  expect(ticks.length).toBeLessThanOrEqual(120);
  for (let i = 1; i < ticks.length; i++) {
    expect(ticks[i]!).toBeGreaterThan(ticks[i - 1]!);
  }
});

test("computeSentenceWindow renders all rows below threshold and windows long lists", () => {
  const shortList = makeSentences(WINDOW_THRESHOLD);
  const shortWin = computeSentenceWindow({
    sentences: shortList,
    scrollOffsetY: 0,
    viewportHeight: 400,
  });
  expect(shortWin.start).toBe(0);
  expect(shortWin.end).toBe(WINDOW_THRESHOLD);
  expect(shortWin.topSpacerHeight).toBe(0);
  expect(shortWin.bottomSpacerHeight).toBe(0);

  const longList = makeSentences(1200);
  const midOffset = computeSentenceWindow({
    sentences: longList,
    scrollOffsetY: 0,
    viewportHeight: 400,
  }).offsetForIndex(600);
  const longWin = computeSentenceWindow({
    sentences: longList,
    scrollOffsetY: midOffset,
    viewportHeight: 400,
    overscan: 10,
  });
  expect(longWin.start).toBeGreaterThan(500);
  expect(longWin.end).toBeLessThan(700);
  expect(longWin.end - longWin.start).toBeLessThan(50);
  expect(longWin.topSpacerHeight).toBeGreaterThan(0);
  expect(longWin.bottomSpacerHeight).toBeGreaterThan(0);
});

test("computePlayerLayout expands video to full viewport when showSubtitles is false", () => {
  const hidden = computePlayerLayout("side", 1280, 800, 16 / 9, false);
  expect(hidden.mainWidth).toBe(1280);
  expect(hidden.subtitleWidth).toBe(0);
  expect(hidden.videoWidth).toBe(1280);
  expect(hidden.videoHeight).toBe(800);
});

test("normalizeSettings defaults showSubtitles to true and preserves false", () => {
  expect(normalizeSettings({}).showSubtitles).toBe(true);
  expect(normalizeSettings({ showSubtitles: false }).showSubtitles).toBe(false);
});
