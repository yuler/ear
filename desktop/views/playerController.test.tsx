import { signal } from "nsh";
import { expect, test } from "nsh/test";
import { normalizeEntry } from "../library/index";
import { createPlayerController } from "./playerController";

test("createPlayerController does not reload captions when only video dimensions change", async () => {
  const entry = signal(
    normalizeEntry({
      videoId: "dim-stable-1",
      title: "Dimension Stability",
      url: "",
      videoPath: "/downloads/dim-stable-1.mp4",
      captionsPath: null,
    }),
  );

  const ctl = createPlayerController({
    entry,
    onClose: () => {},
  });

  await new Promise((r) => setTimeout(r, 30));
  expect(ctl.loadingSentences()).toBe(false);

  // Updating videoWidth/videoHeight on the same entry must not reset loadingSentences.
  entry.set({ ...entry(), videoWidth: 720, videoHeight: 1280 });
  expect(ctl.loadingSentences()).toBe(false);
});

test("createPlayerController toggles bilingual mode only when secondary captions exist", () => {
  const entry = signal(
    normalizeEntry({
      videoId: "bilingual-ctl-1",
      title: "Bilingual Test",
      url: "",
      videoPath: "/downloads/bilingual-ctl-1.mp4",
      captionsPath: null,
    }),
  );

  const ctl = createPlayerController({
    entry,
    onClose: () => {},
  });

  // No secondary captions yet -> toggleBilingual is a safe no-op
  expect(ctl.hasSecondaryCaptions()).toBe(false);
  const initialBilingual = ctl.showBilingual();
  ctl.toggleBilingual();
  expect(ctl.showBilingual()).toBe(initialBilingual);

  // Once sentences with secondaryText are loaded, toggleBilingual flips cleanly
  ctl.sentences.set([
    {
      index: 0,
      startMs: 0,
      endMs: 2000,
      text: "Hello world.",
      secondaryText: "你好世界。",
      wordCount: 2,
      wpm: 60,
      difficulty: "i-1",
    },
  ]);
  expect(ctl.hasSecondaryCaptions()).toBe(true);
  ctl.toggleBilingual();
  expect(ctl.showBilingual()).toBe(!initialBilingual);
  ctl.toggleBilingual();
  expect(ctl.showBilingual()).toBe(initialBilingual);
});
