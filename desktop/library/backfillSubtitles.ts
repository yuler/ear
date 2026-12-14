import { exists, mkdir, readdir, readFile, writeFile } from "fs/promises";
import { pickDefaultTrack } from "../appPreview";
import type { MirrorDeviceVideo } from "../mirror/service";
import {
  resolveDefaultSecondaryLang,
  type EarLocale,
  type SecondarySubtitleLang,
} from "../store";
import { hostFetch } from "../youtube/host";
import {
  captionTrackBadge,
  captionTrackId,
  cleanCaptionTrackName,
  isAutoCaptionTrack,
  loadLessonFromParsed,
  parseYouTubeWithRust,
} from "../youtube/parse";
import {
  pickDefaultSecondaryTrack,
  SECONDARY_TRACK_NONE,
} from "../youtube/secondaryTracks";
import type { LoadedLesson, ParsedVideo } from "../youtube/types";
import { readEntry, upsertEntry } from "./index";
import {
  captionsFile,
  entryDir,
  secondaryCaptionsFile,
  stagedCaptionsDir,
  stagedCaptionsFile,
  stagedCaptionsMetaFile,
  stagedCaptionsRoot,
  stagedSecondaryCaptionsFile,
} from "./paths";

export interface StagedCaptionMeta {
  videoId: string;
  subtitleLabel: string | null;
  subtitleIsAuto: boolean | null;
  secondarySubtitleLabel: string | null;
  secondarySubtitleIsAuto: boolean | null;
  hasCaptions: boolean;
  hasSecondaryCaptions: boolean;
  updatedAt: number;
}

export type SubtitleStatusKind = "none" | "single" | "bilingual" | "pending_sync";

export type BackfillVideoInput = {
  videoId: string;
  url?: string | null;
  title?: string | null;
};

export type BackfillVideoResult =
  | {
      ok: true;
      videoId: string;
      staged: boolean;
      hasCaptions: boolean;
      hasSecondaryCaptions: boolean;
      subtitleLabel: string | null;
      secondarySubtitleLabel: string | null;
    }
  | {
      ok: false;
      videoId: string;
      error: string;
    };

export type BackfillDeps = {
  parseVideo?: (url: string) => Promise<ParsedVideo>;
  loadLesson?: (
    parsed: ParsedVideo,
    primaryTrackId: string | null,
    secondaryTrackId: string | null,
  ) => Promise<LoadedLesson>;
};

/** Classify an iOS video's subtitle state, factoring in Mac-side staged updates awaiting sync. */
export function resolveDeviceVideoSubtitleStatus(
  item: Pick<
    MirrorDeviceVideo,
    "hasCaptions" | "hasSecondaryCaptions" | "updatedAt"
  >,
  stagedMeta: StagedCaptionMeta | null | undefined,
): SubtitleStatusKind {
  if (
    stagedMeta &&
    stagedMeta.updatedAt > (item.updatedAt ?? 0) &&
    ((stagedMeta.hasCaptions && !item.hasCaptions) ||
      (stagedMeta.hasSecondaryCaptions && !item.hasSecondaryCaptions) ||
      stagedMeta.updatedAt > (item.updatedAt ?? 0))
  ) {
    // If iOS already has both captions and a newer/equal timestamp, it's synced;
    // otherwise Mac has a staged refresh waiting for iOS to pull.
    return "pending_sync";
  }
  if (item.hasCaptions && item.hasSecondaryCaptions) return "bilingual";
  if (item.hasCaptions) return "single";
  return "none";
}

/** True when a device video is missing primary captions or (when bilingual is enabled) secondary captions. */
export function deviceVideoNeedsSubtitles(
  item: Pick<
    MirrorDeviceVideo,
    "hasCaptions" | "hasSecondaryCaptions" | "updatedAt"
  >,
  stagedMeta: StagedCaptionMeta | null | undefined,
  wantBilingual: boolean,
): boolean {
  const status = resolveDeviceVideoSubtitleStatus(item, stagedMeta);
  if (status === "pending_sync") return false;
  if (!item.hasCaptions) return true;
  if (wantBilingual && !item.hasSecondaryCaptions) return true;
  return false;
}

/** Read metadata for all Mac-staged caption packages (`mirror-captions/<videoId>/meta.json`). */
export async function readStagedCaptionMetaMap(): Promise<
  Record<string, StagedCaptionMeta>
> {
  let root: string;
  try {
    root = stagedCaptionsRoot();
  } catch {
    return {};
  }
  if (!(await exists(root))) return {};
  const result: Record<string, StagedCaptionMeta> = {};
  try {
    const entries = await readdir(root);
    for (const name of entries) {
      if (!name || name.startsWith(".")) continue;
      const metaPath = stagedCaptionsMetaFile(name);
      if (!(await exists(metaPath))) continue;
      try {
        const raw = await readFile(metaPath, "utf8");
        const parsed = JSON.parse(raw) as Partial<StagedCaptionMeta>;
        if (!parsed || typeof parsed !== "object") continue;
        result[name] = {
          videoId: parsed.videoId || name,
          subtitleLabel:
            typeof parsed.subtitleLabel === "string"
              ? parsed.subtitleLabel
              : null,
          subtitleIsAuto:
            typeof parsed.subtitleIsAuto === "boolean"
              ? parsed.subtitleIsAuto
              : null,
          secondarySubtitleLabel:
            typeof parsed.secondarySubtitleLabel === "string"
              ? parsed.secondarySubtitleLabel
              : null,
          secondarySubtitleIsAuto:
            typeof parsed.secondarySubtitleIsAuto === "boolean"
              ? parsed.secondarySubtitleIsAuto
              : null,
          hasCaptions: Boolean(parsed.hasCaptions),
          hasSecondaryCaptions: Boolean(parsed.hasSecondaryCaptions),
          updatedAt:
            typeof parsed.updatedAt === "number" ? parsed.updatedAt : 0,
        };
      } catch {
        // skip unreadable meta
      }
    }
  } catch {
    // ignore missing dir
  }
  return result;
}

/**
 * Re-fetch primary + secondary subtitles from YouTube for an existing video
 * without downloading any video/audio media.
 *
 * - If the video exists in Mac's local library, updates its local captions & metadata.
 * - Otherwise (iOS-only video), writes to `mirror-captions/<videoId>/` so `ear serve`
 *   delivers the updated captions to iOS on next poll without polluting Mac's library.
 */
export async function backfillSubtitlesForVideo(
  input: BackfillVideoInput,
  options: {
    secondaryPref: SecondarySubtitleLang;
    appLanguage: EarLocale;
    deps?: BackfillDeps;
  },
): Promise<BackfillVideoResult> {
  const videoId = input.videoId.trim();
  const watchUrl =
    input.url?.trim() || `https://www.youtube.com/watch?v=${videoId}`;

  try {
    const parseFn =
      options.deps?.parseVideo ?? ((u: string) => parseYouTubeWithRust(u));
    const loadFn =
      options.deps?.loadLesson ??
      ((
        p: ParsedVideo,
        primaryId: string | null,
        secondaryId: string | null,
      ) =>
        loadLessonFromParsed(p, {
          trackId: primaryId,
          secondaryTrackId:
            secondaryId === SECONDARY_TRACK_NONE ? null : secondaryId,
          fetchImpl: hostFetch,
        }));

    const parsed = await parseFn(watchUrl);
    const tracks = parsed.captionTracks ?? [];
    if (tracks.length === 0) {
      return {
        ok: false,
        videoId,
        error: "No subtitles available on YouTube",
      };
    }

    const primaryTrack = pickDefaultTrack(tracks, {
      title: input.title || parsed.title,
    });
    const primaryTrackId = primaryTrack ? captionTrackId(primaryTrack) : null;

    const targetSecondaryLang = resolveDefaultSecondaryLang({
      defaultSecondarySubtitle: options.secondaryPref,
      language: options.appLanguage,
    });
    const secondaryTrackId = targetSecondaryLang
      ? pickDefaultSecondaryTrack(tracks, primaryTrack, targetSecondaryLang)
          .trackId
      : SECONDARY_TRACK_NONE;

    const lesson = await loadFn(parsed, primaryTrackId, secondaryTrackId);
    const hasPrimary = lesson.cues.length > 0;
    const hasSecondary = Boolean(
      lesson.secondaryTrack && (lesson.secondaryCues?.length ?? 0) > 0,
    );
    if (!hasPrimary) {
      return {
        ok: false,
        videoId,
        error: "Subtitle track returned empty cues",
      };
    }

    const subtitleLabel = lesson.track
      ? `${cleanCaptionTrackName(lesson.track)} · ${captionTrackBadge(lesson.track).shortLabel}`
      : null;
    const subtitleIsAuto = lesson.track
      ? isAutoCaptionTrack(lesson.track)
      : null;
    const secondarySubtitleLabel =
      hasSecondary && lesson.secondaryTrack
        ? `${cleanCaptionTrackName(lesson.secondaryTrack)} · ${captionTrackBadge(lesson.secondaryTrack).shortLabel}`
        : null;
    const secondarySubtitleIsAuto =
      hasSecondary && lesson.secondaryTrack
        ? isAutoCaptionTrack(lesson.secondaryTrack)
        : null;

    const now = Date.now();
    const localEntry = await readEntry(videoId);

    const primaryPayload = JSON.stringify(
      {
        videoId,
        title: lesson.video.title || input.title || videoId,
        track: lesson.track,
        cues: lesson.cues,
      },
      null,
      2,
    );
    const secondaryPayload = hasSecondary
      ? JSON.stringify(
          {
            videoId,
            title: lesson.video.title || input.title || videoId,
            track: lesson.secondaryTrack,
            cues: lesson.secondaryCues,
          },
          null,
          2,
        )
      : null;

    if (localEntry) {
      await mkdir(entryDir(videoId), { recursive: true });
      const capPath = captionsFile(videoId);
      await writeFile(capPath, primaryPayload);
      let secPath: string | null = localEntry.secondaryCaptionsPath ?? null;
      if (secondaryPayload) {
        secPath = secondaryCaptionsFile(videoId);
        await writeFile(secPath, secondaryPayload);
      }
      await upsertEntry({
        ...localEntry,
        captionsPath: capPath,
        secondaryCaptionsPath: secPath,
        subtitleLabel,
        subtitleIsAuto,
        secondarySubtitleLabel:
          secondarySubtitleLabel ?? localEntry.secondarySubtitleLabel ?? null,
        secondarySubtitleIsAuto:
          secondarySubtitleIsAuto ?? localEntry.secondarySubtitleIsAuto ?? null,
        updatedAt: now,
      });
      return {
        ok: true,
        videoId,
        staged: false,
        hasCaptions: true,
        hasSecondaryCaptions: hasSecondary,
        subtitleLabel,
        secondarySubtitleLabel,
      };
    }

    // iOS-only video: write to dedicated mirror-captions staging folder.
    await mkdir(stagedCaptionsDir(videoId), { recursive: true });
    await writeFile(stagedCaptionsFile(videoId), primaryPayload);
    if (secondaryPayload) {
      await writeFile(stagedSecondaryCaptionsFile(videoId), secondaryPayload);
    }
    const meta: StagedCaptionMeta = {
      videoId,
      subtitleLabel,
      subtitleIsAuto,
      secondarySubtitleLabel,
      secondarySubtitleIsAuto,
      hasCaptions: true,
      hasSecondaryCaptions: hasSecondary,
      updatedAt: now,
    };
    await writeFile(
      stagedCaptionsMetaFile(videoId),
      JSON.stringify(meta, null, 2),
    );
    return {
      ok: true,
      videoId,
      staged: true,
      hasCaptions: true,
      hasSecondaryCaptions: hasSecondary,
      subtitleLabel,
      secondarySubtitleLabel,
    };
  } catch (e) {
    return {
      ok: false,
      videoId,
      error: e instanceof Error ? e.message : String(e),
    };
  }
}
