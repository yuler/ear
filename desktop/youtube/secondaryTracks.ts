import {
  captionTrackId,
  cleanCaptionTrackName,
  isAutoCaptionTrack,
} from "./parse";
import type { CaptionTrack } from "./types";

/** Sentinel ID when the user opts out of downloading a secondary subtitle. */
export const SECONDARY_TRACK_NONE = "__none__";

const COMMON_TRANSLATION_LANGS: ReadonlyArray<{ code: string; name: string }> = [
  { code: "zh-Hans", name: "简体中文" },
  { code: "zh-Hant", name: "繁體中文" },
  { code: "en", name: "English" },
  { code: "ja", name: "日本語" },
  { code: "ko", name: "한국어" },
];

export function secondaryLangDisplayName(langCode: string): string {
  const lower = langCode.trim().toLowerCase();
  for (const item of COMMON_TRANSLATION_LANGS) {
    if (item.code.toLowerCase() === lower) return item.name;
  }
  if (lower === "zh-cn" || lower === "zh") return "简体中文";
  if (lower === "zh-tw" || lower === "zh-hk") return "繁體中文";
  if (lower.startsWith("en-")) return "English";
  return langCode;
}

export function baseLangCode(lang: string): string {
  return lang.trim().toLowerCase().split(/[-_]/)[0] ?? "";
}

/** Match exact language code or same base language (e.g. zh-Hans matches zh-CN / zh). */
export function matchesSecondaryLanguage(
  track: CaptionTrack,
  targetLang: string,
): boolean {
  const t = track.languageCode.trim().toLowerCase();
  const want = targetLang.trim().toLowerCase();
  if (!t || !want) return false;
  if (t === want) return true;
  if (want === "zh-hans") {
    return t === "zh-cn" || t === "zh-sg" || t === "zh" || t.startsWith("zh-hans");
  }
  if (want === "zh-hant") {
    return t === "zh-tw" || t === "zh-hk" || t.startsWith("zh-hant");
  }
  return baseLangCode(t) === baseLangCode(want);
}

/** Append or replace `tlang=<lang>` on a YouTube timedtext baseUrl. */
export function buildTranslatedCaptionUrl(
  baseUrl: string,
  tlang: string,
): string {
  const target = tlang.trim();
  if (!baseUrl || !target) return baseUrl;
  const qIdx = baseUrl.indexOf("?");
  if (qIdx < 0) return `${baseUrl}?tlang=${encodeURIComponent(target)}`;
  const prefix = baseUrl.slice(0, qIdx);
  const query = baseUrl.slice(qIdx + 1);
  const params = query
    .split("&")
    .filter((p) => p.length > 0 && !p.startsWith("tlang="));
  params.push(`tlang=${encodeURIComponent(target)}`);
  return `${prefix}?${params.join("&")}`;
}

export function makeTranslatedTrack(
  source: CaptionTrack,
  targetLang: string,
): CaptionTrack {
  return {
    trackId: `tlang:${targetLang}`,
    languageCode: targetLang,
    name: secondaryLangDisplayName(targetLang),
    baseUrl: buildTranslatedCaptionUrl(source.baseUrl, targetLang),
    kind: "asr",
    isAuto: true,
    isTranslatable: false,
    isTranslated: true,
  };
}

function findTranslatableSource(
  tracks: readonly CaptionTrack[],
  primaryTrack: CaptionTrack | null,
): CaptionTrack | null {
  if (primaryTrack && primaryTrack.baseUrl && primaryTrack.isTranslatable !== false) {
    return primaryTrack;
  }
  const explicit = tracks.find((t) => t.baseUrl && t.isTranslatable === true);
  if (explicit) return explicit;
  return (
    tracks.find((t) => t.baseUrl && !isAutoCaptionTrack(t)) ??
    tracks.find((t) => Boolean(t.baseUrl)) ??
    primaryTrack ??
    tracks[0] ??
    null
  );
}

export type SecondaryAutoMatchReason = "manual" | "auto" | "tlang" | "none";

export type SecondarySelectionResult = {
  track: CaptionTrack | null;
  trackId: string;
  reason: SecondaryAutoMatchReason;
};

/**
 * Pick the default secondary subtitle for a video given the chosen primary track
 * and the user's preferred native language (null = Off).
 *
 * Priority:
 * 1. Native manual track (different from primary)
 * 2. Native auto track (different from primary)
 * 3. YouTube native machine translation (`tlang=<preferredLang>`) from a translatable source track
 * 4. None (when preferredLang is null or matches the primary track's language)
 */
export function pickDefaultSecondaryTrack(
  tracks: readonly CaptionTrack[],
  primaryTrack: CaptionTrack | null,
  preferredLang: string | null,
): SecondarySelectionResult {
  if (!preferredLang || tracks.length === 0) {
    return { track: null, trackId: SECONDARY_TRACK_NONE, reason: "none" };
  }
  const primaryId = primaryTrack ? captionTrackId(primaryTrack) : null;
  if (primaryTrack && baseLangCode(primaryTrack.languageCode) === baseLangCode(preferredLang)) {
    return { track: null, trackId: SECONDARY_TRACK_NONE, reason: "none" };
  }

  const others = tracks.filter((t) => captionTrackId(t) !== primaryId);
  const manual = others.find(
    (t) => matchesSecondaryLanguage(t, preferredLang) && !isAutoCaptionTrack(t),
  );
  if (manual) {
    return { track: manual, trackId: captionTrackId(manual), reason: "manual" };
  }
  const auto = others.find((t) => matchesSecondaryLanguage(t, preferredLang));
  if (auto) {
    return { track: auto, trackId: captionTrackId(auto), reason: "auto" };
  }

  const source = findTranslatableSource(tracks, primaryTrack);
  if (source) {
    const translated = makeTranslatedTrack(source, preferredLang);
    return {
      track: translated,
      trackId: captionTrackId(translated),
      reason: "tlang",
    };
  }

  return { track: null, trackId: SECONDARY_TRACK_NONE, reason: "none" };
}

/**
 * Build compact inline pills + overflow choices for the Secondary Subtitle row in ClipboardCard.
 */
export function buildSecondaryTrackOptions(
  tracks: readonly CaptionTrack[],
  primaryTrack: CaptionTrack | null,
  preferredLang: string | null,
  selectedSecondaryId: string | null,
): {
  inline: CaptionTrack[];
  overflow: CaptionTrack[];
  defaultSelection: SecondarySelectionResult;
} {
  const defaultSelection = pickDefaultSecondaryTrack(
    tracks,
    primaryTrack,
    preferredLang,
  );
  const primaryId = primaryTrack ? captionTrackId(primaryTrack) : null;
  const source = findTranslatableSource(tracks, primaryTrack);

  const candidates: CaptionTrack[] = [];
  const seen = new Set<string>();
  const pushUnique = (t: CaptionTrack | null | undefined) => {
    if (!t) return;
    const id = captionTrackId(t);
    if (id === primaryId || seen.has(id)) return;
    seen.add(id);
    candidates.push(t);
  };

  // 1. Default match first (if any)
  pushUnique(defaultSelection.track);

  // 2. If preferredLang has a manual track AND we can also offer tlang or vice versa
  if (preferredLang && source && defaultSelection.reason === "manual") {
    pushUnique(makeTranslatedTrack(source, preferredLang));
  }

  // 3. Other native tracks (manual first, then auto)
  const sortedNative = [...tracks]
    .filter((t) => captionTrackId(t) !== primaryId)
    .sort((a, b) => Number(isAutoCaptionTrack(a)) - Number(isAutoCaptionTrack(b)));
  for (const t of sortedNative) pushUnique(t);

  // 4. Common machine-translation fallbacks for languages not already represented
  if (source) {
    for (const lang of COMMON_TRANSLATION_LANGS) {
      if (primaryTrack && baseLangCode(primaryTrack.languageCode) === baseLangCode(lang.code)) {
        continue;
      }
      const alreadyHasLang = candidates.some((c) =>
        matchesSecondaryLanguage(c, lang.code),
      );
      if (!alreadyHasLang) {
        pushUnique(makeTranslatedTrack(source, lang.code));
      }
    }
  }

  // Keep at most 2 inline pills (plus the "None" pill = 3 pills total) so the row stays compact.
  const maxInline = 2;
  const selectedIdx =
    selectedSecondaryId && selectedSecondaryId !== SECONDARY_TRACK_NONE
      ? candidates.findIndex((t) => captionTrackId(t) === selectedSecondaryId)
      : -1;

  let inline: CaptionTrack[];
  let overflow: CaptionTrack[];
  if (candidates.length <= maxInline) {
    inline = candidates;
    overflow = [];
  } else if (selectedIdx >= maxInline) {
    inline = [candidates[0]!, candidates[selectedIdx]!];
    overflow = candidates.filter((_, idx) => idx >= 1 && idx !== selectedIdx);
  } else {
    inline = candidates.slice(0, maxInline);
    overflow = candidates.slice(maxInline);
  }

  return { inline, overflow, defaultSelection };
}

/** Resolve a selected secondaryTrackId (native ID, `tlang:<lang>`, or `__none__`) into a CaptionTrack. */
export function resolveSecondaryTrackById(
  tracks: readonly CaptionTrack[],
  primaryTrack: CaptionTrack | null,
  secondaryTrackId: string | null | undefined,
): CaptionTrack | null {
  if (!secondaryTrackId || secondaryTrackId === SECONDARY_TRACK_NONE) {
    return null;
  }
  if (secondaryTrackId.startsWith("tlang:")) {
    const lang = secondaryTrackId.slice("tlang:".length).trim();
    if (!lang) return null;
    const source = findTranslatableSource(tracks, primaryTrack);
    return source ? makeTranslatedTrack(source, lang) : null;
  }
  return tracks.find((t) => captionTrackId(t) === secondaryTrackId) ?? null;
}

/** Short label for a secondary track pill, e.g. "简体中文 · 人工" or "简体中文 · 机翻". */
export function secondaryTrackShortLabel(
  track: CaptionTrack,
  labels: { manual: string; translated: string; auto: string },
): string {
  const name = cleanCaptionTrackName(track);
  if (track.isTranslated) return `${name} · ${labels.translated}`;
  if (isAutoCaptionTrack(track)) return `${name} · ${labels.auto}`;
  return `${name} · ${labels.manual}`;
}
