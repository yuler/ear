import { expect, test } from "nsh/test";
import {
  deviceVideoNeedsSubtitles,
  resolveDeviceVideoSubtitleStatus,
  type StagedCaptionMeta,
} from "./backfillSubtitles";
import { filterDeviceVideos } from "../views/DeviceLibraryView";
import type { MirrorDeviceVideo } from "../mirror/service";

function makeDeviceVideo(
  overrides: Partial<MirrorDeviceVideo> = {},
): MirrorDeviceVideo {
  return {
    videoId: "vid12345678",
    title: "Sample iOS Video",
    thumbnailUrl: "https://i.ytimg.com/vi/vid12345678/hqdefault.jpg",
    url: "https://www.youtube.com/watch?v=vid12345678",
    durationMs: 120_000,
    hasCaptions: false,
    hasSecondaryCaptions: false,
    subtitleLabel: null,
    secondarySubtitleLabel: null,
    updatedAt: 1_000,
    ...overrides,
  };
}

test("resolveDeviceVideoSubtitleStatus classifies none, single, bilingual, and pending_sync", () => {
  const noCaps = makeDeviceVideo();
  expect(resolveDeviceVideoSubtitleStatus(noCaps, null)).toBe("none");

  const single = makeDeviceVideo({ hasCaptions: true });
  expect(resolveDeviceVideoSubtitleStatus(single, null)).toBe("single");

  const bilingual = makeDeviceVideo({
    hasCaptions: true,
    hasSecondaryCaptions: true,
  });
  expect(resolveDeviceVideoSubtitleStatus(bilingual, null)).toBe("bilingual");

  const staged: StagedCaptionMeta = {
    videoId: "vid12345678",
    subtitleLabel: "English",
    subtitleIsAuto: false,
    secondarySubtitleLabel: "简体中文 · CC",
    secondarySubtitleIsAuto: true,
    hasCaptions: true,
    hasSecondaryCaptions: true,
    updatedAt: 2_000,
  };
  expect(resolveDeviceVideoSubtitleStatus(single, staged)).toBe("pending_sync");
  expect(
    resolveDeviceVideoSubtitleStatus(
      { ...bilingual, updatedAt: 2_500 },
      staged,
    ),
  ).toBe("bilingual");
});

test("deviceVideoNeedsSubtitles respects wantBilingual and pending_sync", () => {
  const noCaps = makeDeviceVideo();
  const single = makeDeviceVideo({ hasCaptions: true });
  const bilingual = makeDeviceVideo({
    hasCaptions: true,
    hasSecondaryCaptions: true,
  });
  const staged: StagedCaptionMeta = {
    videoId: "vid12345678",
    subtitleLabel: "English",
    subtitleIsAuto: false,
    secondarySubtitleLabel: "简体中文 · CC",
    secondarySubtitleIsAuto: true,
    hasCaptions: true,
    hasSecondaryCaptions: true,
    updatedAt: 2_000,
  };

  expect(deviceVideoNeedsSubtitles(noCaps, null, true)).toBe(true);
  expect(deviceVideoNeedsSubtitles(noCaps, null, false)).toBe(true);
  expect(deviceVideoNeedsSubtitles(single, null, true)).toBe(true);
  expect(deviceVideoNeedsSubtitles(single, null, false)).toBe(false);
  expect(deviceVideoNeedsSubtitles(bilingual, null, true)).toBe(false);
  expect(deviceVideoNeedsSubtitles(single, staged, true)).toBe(false);
});

test("filterDeviceVideos filters by missing subtitles and search query", () => {
  const items = [
    makeDeviceVideo({
      videoId: "a1",
      title: "Alpha Missing",
      hasCaptions: false,
      hasSecondaryCaptions: false,
    }),
    makeDeviceVideo({
      videoId: "b2",
      title: "Beta Single",
      hasCaptions: true,
      hasSecondaryCaptions: false,
    }),
    makeDeviceVideo({
      videoId: "c3",
      title: "Gamma Bilingual",
      hasCaptions: true,
      hasSecondaryCaptions: true,
    }),
  ];

  expect(filterDeviceVideos(items, "", true, {}, true).map((i) => i.videoId)).toEqual([
    "a1",
    "b2",
  ]);
  expect(filterDeviceVideos(items, "", true, {}, false).map((i) => i.videoId)).toEqual([
    "a1",
  ]);
  expect(filterDeviceVideos(items, "beta", true, {}, true).map((i) => i.videoId)).toEqual([
    "b2",
  ]);
});
