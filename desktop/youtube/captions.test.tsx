import { expect, test } from "nsh/test";
import {
  alignSecondaryCuesToSentences,
  countWords,
  difficultyFromWpm,
  sentencesFromCues,
} from "./captions";
import { extractVideoId, sliceBalancedObject } from "./parse";

test("extractVideoId handles urls and bare ids", () => {
  expect(extractVideoId("dQw4w9WgXcQ")).toBe("dQw4w9WgXcQ");
  expect(
    extractVideoId("https://www.youtube.com/watch?v=dQw4w9WgXcQ"),
  ).toBe("dQw4w9WgXcQ");
  expect(extractVideoId("https://youtu.be/dQw4w9WgXcQ")).toBe("dQw4w9WgXcQ");
  expect(extractVideoId("nope")).toBe(null);
});

test("sliceBalancedObject reads nested json", () => {
  const src = 'prefix={"a":{"b":1},"c":"}"} trailing';
  const start = src.indexOf("{");
  const sliced = sliceBalancedObject(src, start);
  expect(sliced).toBe('{"a":{"b":1},"c":"}"}');
  expect(JSON.parse(sliced!).c).toBe("}");
});

test("difficultyFromWpm uses i-1 / i+1 / Hard thresholds", () => {
  expect(difficultyFromWpm(144)).toBe("i-1");
  expect(difficultyFromWpm(145)).toBe("i+1");
  expect(difficultyFromWpm(180)).toBe("i+1");
  expect(difficultyFromWpm(181)).toBe("Hard");
});

test("sentencesFromCues maps raw cues 1:1 without merging, splitting, or padding", () => {
  const cues = [
    { startMs: 1000, endMs: 2000, text: "  Hello world. " },
    { startMs: 2000, endMs: 2200, text: "   " },
    { startMs: 2200, endMs: 4200, text: "going to school today." },
  ];
  const sentences = sentencesFromCues(cues);
  expect(sentences.length).toBe(2);
  expect(sentences[0]!.index).toBe(0);
  expect(sentences[0]!.startMs).toBe(1000);
  expect(sentences[0]!.endMs).toBe(2000);
  expect(sentences[0]!.text).toBe("Hello world.");
  expect(sentences[0]!.wordCount).toBe(2);
  expect(sentences[0]!.difficulty).toBe(difficultyFromWpm(sentences[0]!.wpm));

  expect(sentences[1]!.index).toBe(1);
  expect(sentences[1]!.startMs).toBe(2200);
  expect(sentences[1]!.endMs).toBe(4200);
  expect(sentences[1]!.text).toBe("going to school today.");
  expect(countWords(sentences[1]!.text)).toBe(4);
});

test("alignSecondaryCuesToSentences aligns by primary-anchored time overlap", () => {
  const primary = [
    { startMs: 0, endMs: 4000, text: "How do you explain it?" },
    { startMs: 4000, endMs: 8000, text: "Year after year they innovate." },
    { startMs: 8000, endMs: 11000, text: "Short one." },
    { startMs: 11000, endMs: 14000, text: "Short two." },
  ];
  const secondary = [
    // Two short CJK cues inside primary[0] + tiny 100ms bleed into primary[1]
    { startMs: 0, endMs: 1800, text: "你怎么解释" },
    { startMs: 1800, endMs: 4100, text: "这件事？" },
    // Clean match for primary[1]
    { startMs: 4200, endMs: 7900, text: "年复一年他们都在创新。" },
    // One long secondary cue spanning both primary[2] and primary[3]
    { startMs: 8000, endMs: 14000, text: "跨越两句的长译文" },
  ];

  const aligned = sentencesFromCues(primary, secondary);
  expect(aligned.length).toBe(4);
  expect(aligned[0]!.secondaryText).toBe("你怎么解释这件事？");
  expect(aligned[1]!.secondaryText).toBe("年复一年他们都在创新。");
  expect(aligned[2]!.secondaryText).toBe("跨越两句的长译文");
  expect(aligned[3]!.secondaryText).toBe("跨越两句的长译文");

  // Empty secondary cues keep sentences untouched
  const untouched = alignSecondaryCuesToSentences(sentencesFromCues(primary), []);
  expect(untouched[0]!.secondaryText).toBeUndefined();
});
