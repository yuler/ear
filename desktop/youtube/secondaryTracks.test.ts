import { expect, test } from "nsh/test";
import { normalizeSettings, resolveDefaultSecondaryLang } from "../store";
import {
  buildSecondaryTrackOptions,
  buildTranslatedCaptionUrl,
  pickDefaultSecondaryTrack,
  resolveSecondaryTrackById,
  SECONDARY_TRACK_NONE,
} from "./secondaryTracks";
import type { CaptionTrack } from "./types";

const EN_MANUAL: CaptionTrack = {
  trackId: ".en",
  languageCode: "en",
  name: "English",
  baseUrl: "https://www.youtube.com/api/timedtext?v=abc&lang=en",
  isAuto: false,
  isTranslatable: true,
};

const ZH_MANUAL: CaptionTrack = {
  trackId: ".zh-Hans",
  languageCode: "zh-Hans",
  name: "简体中文",
  baseUrl: "https://www.youtube.com/api/timedtext?v=abc&lang=zh-Hans",
  isAuto: false,
  isTranslatable: true,
};

test("resolveDefaultSecondaryLang follows app locale or explicit override", () => {
  expect(resolveDefaultSecondaryLang(normalizeSettings({ language: "zh" }))).toBe("zh-Hans");
  expect(resolveDefaultSecondaryLang(normalizeSettings({ language: "en" }))).toBe("en");
  expect(
    resolveDefaultSecondaryLang(
      normalizeSettings({ language: "zh", defaultSecondarySubtitle: "off" }),
    ),
  ).toBe(null);
  expect(
    resolveDefaultSecondaryLang(
      normalizeSettings({ language: "en", defaultSecondarySubtitle: "ja" }),
    ),
  ).toBe("ja");
});

test("pickDefaultSecondaryTrack prefers native manual over YouTube tlang fallback", () => {
  const withZh = pickDefaultSecondaryTrack([EN_MANUAL, ZH_MANUAL], EN_MANUAL, "zh-Hans");
  expect(withZh.reason).toBe("manual");
  expect(withZh.trackId).toBe(".zh-Hans");

  const withoutZh = pickDefaultSecondaryTrack([EN_MANUAL], EN_MANUAL, "zh-Hans");
  expect(withoutZh.reason).toBe("tlang");
  expect(withoutZh.trackId).toBe("tlang:zh-Hans");
  expect(withoutZh.track?.baseUrl).toBe(
    "https://www.youtube.com/api/timedtext?v=abc&lang=en&tlang=zh-Hans",
  );
  expect(withoutZh.track?.isTranslated).toBe(true);

  // Same language as primary -> none
  const sameLang = pickDefaultSecondaryTrack([EN_MANUAL], EN_MANUAL, "en");
  expect(sameLang.reason).toBe("none");
  expect(sameLang.trackId).toBe(SECONDARY_TRACK_NONE);
});

test("buildTranslatedCaptionUrl appends or replaces tlang cleanly", () => {
  expect(
    buildTranslatedCaptionUrl("https://www.youtube.com/api/timedtext?v=abc&lang=en", "zh-Hans"),
  ).toBe("https://www.youtube.com/api/timedtext?v=abc&lang=en&tlang=zh-Hans");
  expect(
    buildTranslatedCaptionUrl(
      "https://www.youtube.com/api/timedtext?v=abc&lang=en&tlang=ja",
      "zh-Hans",
    ),
  ).toBe("https://www.youtube.com/api/timedtext?v=abc&lang=en&tlang=zh-Hans");
});

test("buildSecondaryTrackOptions and resolveSecondaryTrackById handle native, tlang, and none", () => {
  const opts = buildSecondaryTrackOptions([EN_MANUAL, ZH_MANUAL], EN_MANUAL, "zh-Hans", null);
  expect(opts.inline.length).toBeGreaterThan(0);
  expect(opts.defaultSelection.trackId).toBe(".zh-Hans");

  const resolvedNative = resolveSecondaryTrackById([EN_MANUAL, ZH_MANUAL], EN_MANUAL, ".zh-Hans");
  expect(resolvedNative?.languageCode).toBe("zh-Hans");

  const resolvedTlang = resolveSecondaryTrackById([EN_MANUAL], EN_MANUAL, "tlang:ja");
  expect(resolvedTlang?.languageCode).toBe("ja");
  expect(resolvedTlang?.baseUrl).toContain("tlang=ja");

  expect(resolveSecondaryTrackById([EN_MANUAL], EN_MANUAL, SECONDARY_TRACK_NONE)).toBe(null);
});
