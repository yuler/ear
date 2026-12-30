import {
  cleanup,
  computed,
  effect,
  keymap,
  lifecycle,
  mount,
  Scroll,
  signal,
  View,
  type InputRef,
} from "nsh";
import { Application, isAvailable } from "nsh/desktop";
import { createSubtitleBackfillController } from "./appBackfill";
import { createDownloadController } from "./appDownloads";
import {
  localDiscoverEntry,
  resolvePlayableSrc,
  revealEntry,
} from "./appMedia";
import { createPreviewController } from "./appPreview";
import { installAppMenu, setupWindowChrome } from "./appWindow";
import { isLinkText, type ClipboardVideoPreview } from "./clipboard";
import { isDevMode } from "./env";
import { deleteEntry, listEntriesSafe, writeEntry } from "./library/index";
import { backfillMissingPosters } from "./library/poster";
import { mediaRoot, openDirectoryOrToast } from "./library/paths";
import { backfillVideoDimensions, needsDimensionProbe } from "./library/probe";
import { queryDiskSpace, type DiskSpaceInfo } from "./library/storage";
import type { LibraryEntry } from "./library/types";
import { noteDownloadError, recheckFfmpeg } from "./ffmpeg/notice";
import { DevRibbon } from "./ui/DevRibbon";
import { refreshCliState } from "./cliCheck";
import { CliPrompt } from "./ui/CliPrompt";
import { FfmpegBanner } from "./ui/FfmpegNotice";
import { initSettings, settings } from "./ui/settings";
import { SettingsModal, type SettingsTab } from "./ui/SettingsModal";
import { shellT } from "./ui/shellI18n";
import { showToast, ToastHost } from "./ui/Toast";
import { TopBar, type AppPage } from "./ui/TopBar";
import { UpdateModal } from "./ui/UpdateModal";
import {
  checkUpdateInBackground,
  dismissGlobalUpdateModal,
  globalUpdateModalOpen,
} from "./updater";
import { DiscoverView } from "./views/discover/DiscoverView";
import {
  discoverItems,
  isDiscoverLoading,
  loadDiscover,
} from "./views/discover/source";
import type { DiscoverItem } from "./views/discover/types";
import {
  mirrorSnapshot,
  onIncomingRemoteCommand,
  startMirrorServer,
} from "./mirror/service";
import { HandoffBanner } from "./views/HandoffBanner";
import { LibraryView } from "./views/LibraryView";
import { VideoDetailView } from "./views/VideoDetailView";
import type { ViewTransitionRect } from "./views/viewTransition";
import { isNativeHost } from "./youtube/host";
import { extractVideoId } from "./youtube/parse";

function App() {
  const url = signal("");
  const activePage = signal<AppPage>("library");
  const savedEntries = signal<LibraryEntry[]>([]);
  const playingEntry = signal<LibraryEntry | null>(null);
  const playingSrc = signal<string | null>(null);
  const playingInitialPosSec = signal<number | null>(null);
  const transitionOriginRect = signal<ViewTransitionRect | null>(null);
  const settingsTab = signal<SettingsTab | null>(null);
  const showSettingsModal = () => settingsTab() !== null;
  const diskSpace = signal<DiskSpaceInfo | null>(null);
  const probedVideoIds = new Set<string>();
  let urlInputRef: InputRef | null = null;
  const downloadFolder = () => mediaRoot(settings().downloadFolder);

  const applyVideoDimensions = (
    updates: Record<string, { width: number; height: number }>,
  ) => {
    const keys = Object.keys(updates);
    if (keys.length === 0) return;
    savedEntries.update((list) =>
      list.map((item) => {
        const dims = updates[item.videoId];
        if (!dims) return item;
        if (item.videoWidth === dims.width && item.videoHeight === dims.height) {
          return item;
        }
        return { ...item, videoWidth: dims.width, videoHeight: dims.height };
      }),
    );
    const curPlaying = playingEntry();
    const curDims = curPlaying ? updates[curPlaying.videoId] : undefined;
    if (
      curPlaying &&
      curDims &&
      (curPlaying.videoWidth !== curDims.width ||
        curPlaying.videoHeight !== curDims.height)
    ) {
      playingEntry.set({
        ...curPlaying,
        videoWidth: curDims.width,
        videoHeight: curDims.height,
      });
    }
  };

  const recordMediaDimensions = (videoId: string, width: number, height: number) => {
    if (width <= 0 || height <= 0) return;
    const roundedW = Math.round(width);
    const roundedH = Math.round(height);
    probedVideoIds.add(videoId);
    applyVideoDimensions({ [videoId]: { width: roundedW, height: roundedH } });
    const existing = savedEntries().find((e) => e.videoId === videoId);
    if (existing) {
      void writeEntry({ ...existing, videoWidth: roundedW, videoHeight: roundedH }).catch(
        () => {},
      );
    }
  };

  let beforeCommitMerge:
    | ((videoId: string, thumbnailUrl: string) => Promise<void>)
    | null = null;
  const findReadyEntry = (videoId: string): LibraryEntry | null =>
    savedEntries().find(
      (e) =>
        e.videoId === videoId &&
        e.state === "ready" &&
        Boolean(e.videoPath || e.audioPath),
    ) ?? null;

  const downloads = createDownloadController({
    savedEntries,
    onError: (message) => {
      noteDownloadError(message);
      showToast(message || shellT().downloadFailed, "error");
    },
    onSecondaryWarning: () => {
      showToast(shellT().secondaryCaptionFailed, "error");
    },
    onBeforeCommitMerge: (videoId, thumbnailUrl) =>
      beforeCommitMerge?.(videoId, thumbnailUrl),
  });
  const preview = createPreviewController(url, {
    shouldSkipAutoClipboard: (vid) =>
      Boolean(findReadyEntry(vid)) ||
      downloads.list().some((d) => d.videoId === vid),
  });

  const isLink = () => isLinkText(url());
  const searchQuery = () => (isLink() ? "" : url().trim());

  const selectPage = (page: AppPage) => {
    activePage.set(page);
  };
  const toggleSettings = () => {
    if (globalUpdateModalOpen()) return;
    settingsTab.set(settingsTab() === null ? "general" : null);
  };
  const toggleShortcuts = () => {
    if (globalUpdateModalOpen()) return;
    settingsTab.set(settingsTab() === "shortcuts" ? null : "shortcuts");
  };
  const focusLink = () => setTimeout(() => urlInputRef?.focus(), 50);

  const mainWindow = setupWindowChrome();
  void checkUpdateInBackground();
  if (isNativeHost()) void recheckFfmpeg();
  if (isNativeHost()) void refreshCliState();
  void loadDiscover();

  const backfill = createSubtitleBackfillController({ savedEntries });
  void backfill.refreshStaged();

  const entriesLoaded = listEntriesSafe().then((entries) => {
    savedEntries.set(entries);
    void backfillMissingPosters(entries, async (updated) => {
      if (unmounted) return;
      // Re-read before writing so a mid-backfill delete/update is not overwritten
      // by the startup snapshot that backfill captured.
      const current = savedEntries().find((e) => e.videoId === updated.videoId);
      if (!current) return;
      const next = { ...current, posterPath: updated.posterPath };
      await writeEntry(next).catch(() => {});
      savedEntries.update((list) =>
        list.map((e) => (e.videoId === updated.videoId ? { ...e, posterPath: updated.posterPath } : e)),
      );
    });
  });
  void initSettings().then((s) => {
    if (s.mirrorEnabled) startMirrorServer();
    if (s.clipboardAuto) {
      void entriesLoaded.then(() => preview.checkClipboard());
    }
  });

  let unmounted = false;
  cleanup(() => {
    unmounted = true;
  });
  cleanup(
    onIncomingRemoteCommand((cmd) => {
      if (cmd.action !== "openVideo" || !cmd.videoId) return;
      const local = findReadyEntry(cmd.videoId);
      if (local) void openEntry(local, null, cmd.positionSec ?? null);
    }),
  );
  effect(() => {
    const list = savedEntries();
    if (!list.some((e) => !probedVideoIds.has(e.videoId) && needsDimensionProbe(e))) {
      return;
    }
    void backfillVideoDimensions(list, probedVideoIds).then((updates) => {
      if (!unmounted) applyVideoDimensions(updates);
    });
  });

  effect(() => {
    const onHome = activePage() === "library" && !playingEntry();
    if (onHome && lifecycle() === "active" && settings().clipboardAuto) {
      void preview.checkClipboard();
    }
  });

  let lastQueriedDir: string | null = null;
  effect(() => {
    const dir = downloadFolder();
    // Re-query when library entry count changes or window becomes active.
    const _count = savedEntries().length;
    const _state = lifecycle();
    let cancelled = false;
    const delayMs = lastQueriedDir !== null && lastQueriedDir !== dir ? 350 : 0;
    const run = () => {
      if (cancelled) return;
      lastQueriedDir = dir;
      void queryDiskSpace(dir).then((info) => {
        if (cancelled) return;
        if (info) {
          diskSpace.set(info);
        } else if (diskSpace()?.path !== dir) {
          diskSpace.set(null);
        }
      });
    };
    const timer = delayMs > 0 ? setTimeout(run, delayMs) : null;
    if (!timer) run();
    return () => {
      cancelled = true;
      if (timer) clearTimeout(timer);
    };
  });

  // Refresh the library for background CLI downloads.
  const hasBackgroundDownload = computed(() =>
    savedEntries().some((e) => e.state === "downloading"),
  );
  effect(() => {
    const live = hasBackgroundDownload();
    if (!live && lifecycle() !== "active") return;
    const interval = setInterval(() => void downloads.refresh(), live ? 500 : 1500);
    return () => clearInterval(interval);
  });

  const downloadPreview = (
    p: ClipboardVideoPreview | null = preview.active(),
    options: { force?: boolean } = {},
  ) => {
    if (!p) return;
    if (!options.force) {
      const existing = findReadyEntry(p.videoId);
      if (existing) {
        preview.reset(p.videoId);
        urlInputRef?.blur();
        void openEntry(existing);
        return;
      }
      if (downloads.list().some((d) => d.videoId === p.videoId)) {
        preview.reset(p.videoId);
        urlInputRef?.blur();
        return;
      }
    }
    const qualityId = preview.qualityId();
    const trackId = preview.trackId();
    const secondaryTrackId = preview.secondaryTrackId();
    preview.reset(p.videoId);
    urlInputRef?.blur();
    void downloads.start({
      videoId: p.videoId,
      url: p.rawUrl,
      title: p.title,
      thumbnailUrl: p.thumbnailUrl,
      qualityId,
      trackId,
      secondaryTrackId,
      parsed: p.parsedVideo ?? null,
      language: p.language ?? null,
      force: options.force,
    });
  };

  const openEntry = async (
    entry: LibraryEntry,
    originRect?: ViewTransitionRect | null,
    initialPositionSec?: number | null,
  ) => {
    const latest =
      savedEntries().find((e) => e.videoId === entry.videoId) ?? entry;
    transitionOriginRect.set(originRect ?? null);
    const src = await resolvePlayableSrc(latest);
    if (!src) {
      showToast(shellT().noLocalFile(latest.title), "error");
      return;
    }
    playingInitialPosSec.set(initialPositionSec ?? null);
    playingSrc.set(src);
    playingEntry.set(latest);
  };

  const deleteLibraryEntry = async (entry: LibraryEntry) => {
    await deleteEntry(entry.videoId, { deleteMediaFile: true });
    await downloads.refresh();
  };

  const deleteLibraryEntries = async (entries: LibraryEntry[]) => {
    for (const entry of entries) {
      await deleteEntry(entry.videoId, { deleteMediaFile: true });
    }
    await downloads.refresh();
  };

  /**
   * Discover card press: open it when already downloaded; otherwise load its
   * URL into the top search bar so the user can pick format & quality first.
   */
  const selectDiscoverItem = async (
    item: DiscoverItem,
    originRect?: ViewTransitionRect | null,
  ) => {
    const existing =
      savedEntries().find((e) => e.videoId === item.videoId && e.state === "ready") ??
      (await localDiscoverEntry(item));
    if (existing) {
      await openEntry(existing, originRect);
      return;
    }
    if (downloads.list().some((d) => d.videoId === item.videoId)) return;
    preview.selectFromDiscover(item);
  };

  const isBackgroundDisabled = () =>
    Boolean(playingEntry()) ||
    showSettingsModal() ||
    globalUpdateModalOpen();

  keymap.bind(
    {
      enter: () => {
        if (isBackgroundDisabled()) return;
        if (preview.active()) downloadPreview();
      },
      "shift+/": toggleShortcuts,
      f1: toggleShortcuts,
    },
    { when: "notEditing" },
  );

  keymap.bind({
    "mod+l": () => {
      if (!isBackgroundDisabled()) focusLink();
    },
    "mod+k": () => {
      if (!isBackgroundDisabled()) focusLink();
    },
    "mod+,": () => {
      if (!playingEntry() && !globalUpdateModalOpen()) {
        toggleSettings();
      }
    },
    "mod+1": () => {
      if (!isBackgroundDisabled()) selectPage("library");
    },
    "mod+2": () => {
      if (!isBackgroundDisabled()) selectPage("discover");
    },
    escape: () => {
      if (globalUpdateModalOpen()) {
        dismissGlobalUpdateModal();
        return;
      }
      if (showSettingsModal()) {
        settingsTab.set(null);
        return;
      }
      // The player closes itself with its own transition.
      if (playingEntry()) return;
      if (preview.active()) {
        preview.dismiss();
        return;
      }
      if (activePage() === "discover") {
        selectPage("library");
      }
    },
  });

  effect(() => {
    if (!isAvailable) return;
    return Application.on("secondInstance", (launch) => {
      try {
        mainWindow?.show();
        mainWindow?.focus();
      } catch {
        // outside a window
      }
      const arg = (launch.args ?? []).find((a) => extractVideoId(a));
      if (arg) {
        preview.undismiss();
        url.set(arg);
      }
    });
  });

  installAppMenu({
    windowRef: mainWindow,
    activePage,
    selectPage,
    toggleSettings,
    focusLink: () => urlInputRef?.focus(),
    readClipboard: () => void preview.checkClipboard(true),
    toggleShortcuts,
  });

  return (
    <View class="relative flex-1 flex-col bg-background pt-[env(safe-area-inset-top)] pb-[env(safe-area-inset-bottom)]">
      <TopBar
        onLogoPress={() => selectPage("library")}
        settingsOpen={showSettingsModal}
        onOpenSettings={toggleSettings}
        onOpenMirrorSettings={() => {
          if (!globalUpdateModalOpen()) settingsTab.set("mirror");
        }}
        url={url}
        isLink={isLink}
        onUrlChange={(v) => {
          url.set(v);
          if (isLinkText(v)) preview.undismiss();
        }}
        onClearUrl={preview.dismiss}
        onInputRef={(ref) => {
          urlInputRef = ref;
        }}
        onSubmit={() => downloadPreview()}
        onReadClipboard={() => void preview.checkClipboard(true)}
        showClipboardButton={() => !settings().clipboardAuto && url().length === 0}
        preview={preview.active}
        parsing={preview.isParsing}
        parseMessage={preview.parseMessage}
        onRetryParse={preview.retryParse}
        selectedQualityId={preview.qualityId}
        onSelectQuality={preview.selectQuality}
        selectedTrackId={preview.trackId}
        onSelectTrack={preview.selectTrack}
        selectedSecondaryTrackId={preview.secondaryTrackId}
        onSelectSecondaryTrack={preview.selectSecondaryTrack}
        existingEntry={() => {
          const cur = preview.active();
          return cur ? findReadyEntry(cur.videoId) : null;
        }}
        isDownloading={() => {
          const cur = preview.active();
          return cur ? downloads.list().some((d) => d.videoId === cur.videoId) : false;
        }}
        onOpenExisting={(entry) => {
          preview.reset(entry.videoId);
          urlInputRef?.blur();
          void openEntry(entry);
        }}
        onRedownload={(p) => downloadPreview(p, { force: true })}
        onDownload={(p) => downloadPreview(p)}
        onDismissPreview={preview.dismiss}
      />

      <FfmpegBanner />
      <CliPrompt />
      <If when={!playingEntry()}>
        <HandoffBanner
          hasLocalEntry={(vid) => Boolean(findReadyEntry(vid))}
          currentVideo={() => {
            const cur = playingEntry();
            return cur ? { videoId: cur.videoId, title: cur.title } : null;
          }}
          onContinue={(session) => {
            const local = findReadyEntry(session.videoId);
            if (!local) {
              showToast(shellT().handoffNotInLibrary, "info");
              return;
            }
            void openEntry(local, null, session.positionSec);
          }}
        />
      </If>

      <If when={activePage() === "library"}>
        <LibraryView
          disabled={isBackgroundDisabled}
          previewOpen={() => Boolean(preview.active())}
          savedEntries={savedEntries}
          activeDownloads={downloads.list}
          searchQuery={searchQuery}
          onClearSearch={() => url.set("")}
          discoverItems={discoverItems}
          discoverLoading={isDiscoverLoading}
          onSelectDiscoverItem={(item, rect) =>
            void selectDiscoverItem(item, rect)
          }
          onOpenDiscover={() => selectPage("discover")}
          onOpenEntry={(entry, rect) => void openEntry(entry, rect)}
          onOpenFolder={(entry) => void revealEntry(entry)}
          downloadFolder={downloadFolder}
          diskSpace={diskSpace}
          onOpenDownloadFolder={() => void openDirectoryOrToast(downloadFolder())}
          onDeleteEntry={(entry) => void deleteLibraryEntry(entry)}
          onDeleteEntries={(entries) => void deleteLibraryEntries(entries)}
          onPauseDownload={downloads.pause}
          onResumeDownload={(vid) => void downloads.resume(vid)}
          onCancelDownload={(vid) => void downloads.cancel(vid)}
          pairedDevices={() => mirrorSnapshot()?.devices ?? []}
          stagedCaptionMap={backfill.stagedMap}
          backfillBusyIds={backfill.busyVideoIds}
          backfillErrors={backfill.errorByVideoId}
          wantBilingualSubtitles={() =>
            settings().defaultSecondarySubtitle !== "off"
          }
          onRefetchSubtitles={(items) => void backfill.refetchMany(items)}
          registerBeforeMerge={(fn) => {
            beforeCommitMerge = fn;
          }}
        />
      </If>

      <If when={activePage() === "discover"}>
        <Scroll class="min-h-0 flex-1">
          <View class="mx-auto w-full max-w-[1440px] px-4 pt-2 pb-4">
            <DiscoverView
              disabled={isBackgroundDisabled}
              previewOpen={() => Boolean(preview.active())}
              onBack={() => selectPage("library")}
              onSelectItem={(item, rect) => void selectDiscoverItem(item, rect)}
              savedEntries={savedEntries}
              activeDownloads={downloads.list}
              searchQuery={searchQuery}
              onClearSearch={() => url.set("")}
            />
          </View>
        </Scroll>
      </If>

      <If when={playingEntry() && playingSrc()}>
        {() => (
          <VideoDetailView
            entry={() => playingEntry()!}
            src={() => playingSrc()!}
            initialPositionSec={() => playingInitialPosSec()}
            originRect={() => transitionOriginRect()}
            disabled={() =>
              showSettingsModal() || globalUpdateModalOpen()
            }
            onMediaDimensions={recordMediaDimensions}
            onClose={() => {
              playingEntry.set(null);
              playingSrc.set(null);
              playingInitialPosSec.set(null);
              transitionOriginRect.set(null);
            }}
          />
        )}
      </If>

      <If when={isDevMode()}>
        <DevRibbon />
      </If>

      <SettingsModal
        open={showSettingsModal}
        activeTab={() => settingsTab() ?? "general"}
        onSelectTab={(tab) => settingsTab.set(tab)}
        onClose={() => settingsTab.set(null)}
      />

      <UpdateModal />

      <ToastHost />
    </View>
  );
}

mount(App);
