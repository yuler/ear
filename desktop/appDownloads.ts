import { signal, type Signal } from "nsh";
import { pickDefaultTrack } from "./appPreview";
import { downloadLesson, isActiveExternalDownload } from "./library/download";
import {
  deleteEntry,
  listEntriesSafe,
  loadLessonFromEntry,
  readEntry,
} from "./library/index";
import type { DownloadTaskProgress, LibraryEntry } from "./library/types";
import { playDingSound } from "./ui/sound";
import { settings } from "./ui/settings";
import {
  configureMergeLayoutAnimation,
  createStaggerScheduler,
  MERGE_DONE_HOLD_MS,
} from "./views/downloadMergeTransition";
import { hostFetch } from "./youtube/host";
import {
  captionTrackId,
  loadLessonFromParsed,
  parseYouTubeWithRust,
} from "./youtube/parse";
import type { LoadedLesson, ParsedVideo, SecondaryCaptionWarning } from "./youtube/types";

/** What to download: a link, with what is known of it for the card. */
export type DownloadRequest = {
  videoId: string;
  url: string;
  title: string;
  thumbnailUrl?: string | null;
  qualityId: string;
  /** The chosen subtitle track; the recommended one when absent. */
  trackId?: string | null;
  /** Optional secondary subtitle track ID (native ID, `tlang:<lang>`, or `__none__`). */
  secondaryTrackId?: string | null;
  /** Metadata already parsed (the link card's), to skip parsing again. */
  parsed?: ParsedVideo | null;
  /** The video's language, to pick its subtitle track (Discover's). */
  language?: string | null;
  /** Re-download and overwrite even if already present in the library. */
  force?: boolean;
};

function delay(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function qualityLabel(qualityId: string): string {
  return qualityId === "audio" ? "Audio (M4A)" : `${qualityId} MP4`;
}

/** A Library entry still downloading (from a previous run or the CLI) as a task. */
function entryAsTask(e: LibraryEntry): DownloadTaskProgress {
  return {
    videoId: e.videoId,
    title: e.title,
    thumbnailUrl: e.thumbnailUrl || `https://i.ytimg.com/vi/${e.videoId}/hqdefault.jpg`,
    qualityLabel: e.quality || "720p",
    subtitleLabel: e.subtitleLabel || "",
    subtitleIsAuto: e.subtitleIsAuto ?? false,
    targetPath: e.videoPath || e.audioPath || "",
    stage: e.state === "paused" ? "paused" : "downloading",
    percent: e.percent ?? 0,
    downloadedBytes: e.downloadedBytes ?? 0,
    totalBytes: e.sizeBytes ?? 0,
    speedBps: e.speedBps ?? 0,
    etaSeconds: e.etaSeconds ?? null,
    source: e.source ?? null,
    error: e.note ?? null,
  };
}

/**
 * Downloads in progress: start (parsing first when needed), pause, resume
 * and cancel, with live progress, and the Library refreshed as they end.
 */
export function createDownloadController(deps: {
  savedEntries: Signal<LibraryEntry[]>;
  onError: (message: string) => void;
  onSecondaryWarning?: (warning: SecondaryCaptionWarning) => void;
  onBeforeCommitMerge?: (
    videoId: string,
    thumbnailUrl: string,
  ) => void | Promise<void>;
}) {
  const tasks = signal<Record<string, DownloadTaskProgress>>({});
  const controllers = new Map<string, AbortController>();
  const busy = new Set<string>();
  const cancelled = new Set<string>();
  const mergeStagger = createStaggerScheduler();

  const setTask = (vid: string, task: DownloadTaskProgress | null) => {
    const next = { ...tasks() };
    if (task) next[vid] = task;
    else delete next[vid];
    tasks.set(next);
  };
  const patchTask = (vid: string, patch: Partial<DownloadTaskProgress>) => {
    const cur = tasks()[vid];
    if (cur) setTask(vid, { ...cur, ...patch });
  };
  const refresh = async () => deps.savedEntries.set(await listEntriesSafe());

  /** Tasks of this run, then entries downloading in the background. */
  const list = (): DownloadTaskProgress[] => {
    const all = { ...tasks() };
    for (const e of deps.savedEntries()) {
      if ((e.state === "downloading" || e.state === "paused") && !all[e.videoId]) {
        all[e.videoId] = entryAsTask(e);
      }
    }
    // Stable order: earliest library entry first; tasks without an entry go last.
    const created = new Map(deps.savedEntries().map((e) => [e.videoId, e.createdAt]));
    const at = (t: DownloadTaskProgress) => created.get(t.videoId) ?? Infinity;
    return Object.values(all).sort((a, b) => (at(a) === at(b) ? 0 : at(a) < at(b) ? -1 : 1));
  };

  const runDownload = async (
    lesson: LoadedLesson,
    qualityId: string,
    existingCtrl?: AbortController,
    force = false,
  ) => {
    const vid = lesson.video.videoId;
    if (cancelled.has(vid)) return;
    patchTask(vid, {
      title: lesson.video.title || tasks()[vid]?.title || vid,
      subtitleLabel: lesson.track?.name ?? "",
      subtitleIsAuto: lesson.track?.isAuto ?? false,
    });
    const ctrl = existingCtrl ?? new AbortController();
    controllers.set(vid, ctrl);
    const { entry, audioNote, alreadyInProgress, alreadyExists } = await downloadLesson(lesson, {
      fetchImpl: hostFetch,
      downloadFolder: settings().downloadFolder,
      qualityId,
      force,
      signal: ctrl.signal,
      isCancelled: () => cancelled.has(vid),
      onProgress: (prog) => {
        if (cancelled.has(vid)) return;
        setTask(vid, prog);
      },
    });
    if (controllers.get(vid) === ctrl) controllers.delete(vid);
    if (cancelled.has(vid)) return;

    if (alreadyInProgress || alreadyExists) {
      setTask(vid, null);
      await refresh();
      return;
    }

    if (entry.state === "paused") {
      patchTask(vid, { stage: "paused", speedBps: 0, etaSeconds: null });
      await refresh();
      return;
    }
    if (entry.state === "error") {
      setTask(vid, null);
      deps.onError(audioNote || entry.note || "Download failed");
      await refresh();
      return;
    }

    patchTask(vid, { percent: 100, stage: "done" });
    playDingSound();
    const thumbnailUrl =
      tasks()[vid]?.thumbnailUrl ||
      entry.thumbnailUrl ||
      `https://i.ytimg.com/vi/${vid}/hqdefault.jpg`;
    // Prefetch refreshed entries during the brief done hold so commit has zero I/O stall.
    const entriesPromise = listEntriesSafe();
    const waitMs = MERGE_DONE_HOLD_MS + mergeStagger.reserveDelayMs();
    await delay(waitMs);
    if (cancelled.has(vid)) return;
    const entries = await entriesPromise;
    if (cancelled.has(vid)) return;
    await deps.onBeforeCommitMerge?.(vid, thumbnailUrl);
    if (cancelled.has(vid)) return;
    // Configure LayoutAnimation immediately before the synchronous state swap.
    configureMergeLayoutAnimation();
    setTask(vid, null);
    deps.savedEntries.set(entries);
  };

  const resolveLesson = async (req: DownloadRequest): Promise<LoadedLesson> => {
    const video = req.parsed ?? (await parseYouTubeWithRust(req.url));
    const track = req.trackId
      ? null
      : pickDefaultTrack(video.captionTracks ?? [], {
          language: req.language,
          title: video.title,
        });
    return loadLessonFromParsed(video, {
      qualityId: req.qualityId,
      trackId: req.trackId ?? (track ? captionTrackId(track) : null),
      secondaryTrackId: req.secondaryTrackId ?? null,
      fetchImpl: hostFetch,
    });
  };

  /** Runs `job` for `vid` unless one runs already; reports what fails. */
  const guarded = async (vid: string, job: () => Promise<void>) => {
    if (busy.has(vid)) return;
    busy.add(vid);
    try {
      await job();
    } catch (e) {
      // A pause or cancel aborts the transfer: that is no failure to report.
      if (cancelled.has(vid) || tasks()[vid]?.stage === "paused") return;
      setTask(vid, null);
      deps.onError(e instanceof Error ? e.message : String(e));
    } finally {
      busy.delete(vid);
      controllers.delete(vid);
    }
  };

  const start = (req: DownloadRequest) => {
    const activeExternal = deps
      .savedEntries()
      .find((e) => e.videoId === req.videoId && isActiveExternalDownload(e));
    if (activeExternal) {
      return refresh();
    }
    if (!req.force) {
      const readyEntry = deps
        .savedEntries()
        .find(
          (e) =>
            e.videoId === req.videoId &&
            e.state === "ready" &&
            Boolean(e.videoPath || e.audioPath),
        );
      if (readyEntry) {
        return refresh();
      }
    }
    cancelled.delete(req.videoId);
    return guarded(req.videoId, async () => {
      const ctrl = new AbortController();
      controllers.set(req.videoId, ctrl);
      setTask(req.videoId, {
        videoId: req.videoId,
        title: req.title,
        thumbnailUrl:
          req.thumbnailUrl || `https://i.ytimg.com/vi/${req.videoId}/hqdefault.jpg`,
        qualityLabel: qualityLabel(req.qualityId),
        subtitleLabel: "",
        subtitleIsAuto: false,
        targetPath: "",
        stage: "starting",
        percent: 0,
        downloadedBytes: 0,
        totalBytes: 0,
        speedBps: 0,
        etaSeconds: null,
      });
      const lesson = await resolveLesson(req);
      if (cancelled.has(req.videoId) || ctrl.signal.aborted) return;
      if (lesson.secondaryWarning) {
        deps.onSecondaryWarning?.(lesson.secondaryWarning);
      }
      await runDownload(lesson, req.qualityId, ctrl, Boolean(req.force));
    });
  };

  const pause = (vid: string) => {
    controllers.get(vid)?.abort();
    controllers.delete(vid);
    patchTask(vid, { stage: "paused", speedBps: 0, etaSeconds: null });
  };

  const resume = async (vid: string) => {
    cancelled.delete(vid);
    const existing = await readEntry(vid);
    if (!existing) return;
    const lesson = await loadLessonFromEntry(existing).catch(() => null);
    if (!lesson) {
      setTask(vid, null);
      void start({
        videoId: vid,
        url: existing.url || `https://www.youtube.com/watch?v=${vid}`,
        title: existing.title,
        thumbnailUrl: existing.thumbnailUrl,
        qualityId: settings().defaultQuality ?? "360p",
      });
      return;
    }
    if (!tasks()[vid]) setTask(vid, entryAsTask(existing));
    patchTask(vid, { stage: "starting", error: null });
    const qualityId =
      lesson.selectedQuality?.id ?? settings().defaultQuality ?? "360p";
    void guarded(vid, () => runDownload(lesson, qualityId));
  };

  const cancel = async (vid: string) => {
    cancelled.add(vid);
    controllers.get(vid)?.abort();
    controllers.delete(vid);
    setTask(vid, null);
    await deleteEntry(vid, { deleteMediaFile: true }).catch(() => {});
    await refresh();
  };

  return { list, start, pause, resume, cancel, refresh };
}

export type DownloadController = ReturnType<typeof createDownloadController>;
