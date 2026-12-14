import { signal, type Signal } from "nsh";
import {
  backfillSubtitlesForVideo,
  readStagedCaptionMetaMap,
  type BackfillVideoInput,
  type StagedCaptionMeta,
} from "./library/backfillSubtitles";
import { listEntriesSafe } from "./library/index";
import type { LibraryEntry } from "./library/types";
import { settings } from "./ui/settings";
import { shellT } from "./ui/shellI18n";
import { showToast } from "./ui/Toast";

/** Manages single and batch subtitle refetching for both Mac-local and iOS-only videos. */
export function createSubtitleBackfillController(deps: {
  savedEntries: Signal<LibraryEntry[]>;
}) {
  const busyVideoIds = signal<Set<string>>(new Set());
  const errorByVideoId = signal<Record<string, string>>({});
  const stagedMap = signal<Record<string, StagedCaptionMeta>>({});

  const refreshStaged = async () => {
    stagedMap.set(await readStagedCaptionMetaMap());
  };

  const setBusy = (videoId: string, active: boolean) => {
    const next = new Set(busyVideoIds());
    if (active) next.add(videoId);
    else next.delete(videoId);
    busyVideoIds.set(next);
  };

  const setError = (videoId: string, message: string | null) => {
    const next = { ...errorByVideoId() };
    if (message) next[videoId] = message;
    else delete next[videoId];
    errorByVideoId.set(next);
  };

  const refetchMany = async (items: readonly BackfillVideoInput[]) => {
    const unique: BackfillVideoInput[] = [];
    const seen = new Set<string>();
    for (const it of items) {
      const vid = it.videoId?.trim();
      if (!vid || seen.has(vid) || busyVideoIds().has(vid)) continue;
      seen.add(vid);
      unique.push({ ...it, videoId: vid });
    }
    if (unique.length === 0) return;

    let okCount = 0;
    let failCount = 0;
    let touchedLocal = false;
    let touchedStaged = false;

    const currentSettings = settings();
    for (const item of unique) {
      setBusy(item.videoId, true);
      setError(item.videoId, null);
      try {
        const res = await backfillSubtitlesForVideo(item, {
          secondaryPref: currentSettings.defaultSecondarySubtitle,
          appLanguage: currentSettings.language,
        });
        if (res.ok) {
          okCount += 1;
          if (res.staged) touchedStaged = true;
          else touchedLocal = true;
        } else {
          failCount += 1;
          setError(item.videoId, res.error);
        }
      } finally {
        setBusy(item.videoId, false);
      }
    }

    if (touchedLocal) {
      deps.savedEntries.set(await listEntriesSafe());
    }
    if (touchedStaged) {
      await refreshStaged();
    }

    const t = shellT();
    if (failCount === 0 && okCount > 0) {
      showToast(t.backfillDoneToast(okCount), "info");
    } else if (okCount > 0 && failCount > 0) {
      showToast(t.backfillPartialToast(okCount, failCount), "error");
    } else if (failCount > 0) {
      const firstErr = unique
        .map((it) => errorByVideoId()[it.videoId])
        .find(Boolean);
      showToast(firstErr || t.stageError, "error");
    }
  };

  return {
    busyVideoIds,
    errorByVideoId,
    stagedMap,
    refreshStaged,
    refetchMany,
  };
}
