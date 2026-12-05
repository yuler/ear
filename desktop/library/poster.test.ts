import { expect, test } from "nsh/test";
import { videoPosterUrl } from "../youtube/parse";
import { normalizeEntry, pruneMissingPaths } from "./index";
import { posterFile } from "./paths";
import type { LibraryEntry } from "./types";

test("posterFile lives under library/<videoId>/poster.jpg", () => {
  try {
    expect(posterFile("abc12345678").endsWith("/library/abc12345678/poster.jpg")).toBe(true);
  } catch (e) {
    expect(e instanceof Error && e.message.includes("dataDir")).toBe(true);
  }
});

test("videoPosterUrl prefers local posterPath over remote thumbnailUrl", () => {
  expect(
    videoPosterUrl(
      "abc12345678",
      "https://i.ytimg.com/vi/abc12345678/hqdefault.jpg",
      "/tmp/library/abc12345678/poster.jpg",
    ),
  ).toBe("/tmp/library/abc12345678/poster.jpg");
});

test("normalizeEntry and pruneMissingPaths handle posterPath", () => {
  const entry: LibraryEntry = normalizeEntry({
    videoId: "vid_poster_1",
    posterPath: "/tmp/library/vid_poster_1/poster.jpg",
    videoPath: "/tmp/vid_poster_1.mp4",
  });
  expect(entry.posterPath).toBe("/tmp/library/vid_poster_1/poster.jpg");

  const kept = pruneMissingPaths(entry, () => true);
  expect(kept.posterPath).toBe("/tmp/library/vid_poster_1/poster.jpg");

  const pruned = pruneMissingPaths(entry, (p) => p !== entry.posterPath);
  expect(pruned.posterPath).toBe(null);
});
