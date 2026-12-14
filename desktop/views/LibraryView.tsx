import { effect, keymap, Scroll, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import type {
  BackfillVideoInput,
  StagedCaptionMeta,
} from "../library/backfillSubtitles";
import type { DiskSpaceInfo } from "../library/storage";
import type { DownloadTaskProgress, LibraryEntry } from "../library/types";
import type { MirrorDevice } from "../mirror/service";
import { ActiveDownloadsSection } from "../ui/ActiveDownloadRow";
import { Icon } from "../ui/Icon";
import { shellT } from "../ui/shellI18n";
import { DeviceLibraryView } from "./DeviceLibraryView";
import type { DiscoverItem } from "./discover/types";
import { LibraryBatchBar } from "./LibraryBatchBar";
import { LibraryCard, POSTER_GRID_STYLE, POSTER_RADIUS } from "./LibraryCards";
// Bottom Discover preview strip lives in ./LibraryDiscoverStrip.tsx.
import { LibraryDiscoverStrip } from "./LibraryDiscoverStrip";
import { LibraryHeader } from "./LibraryHeader";
import {
  createDownloadMergeCoordinator,
  DownloadMergeOverlay,
} from "./downloadMergeTransition";
import {
  buildLibraryContextMenu,
  confirmDelete,
  confirmDeleteMany,
  copyUrlWithToast,
} from "./libraryMenus";
import {
  areAllVisibleSelected,
  completedEntries,
  filterActiveDownloads,
  filterLibraryEntries,
  formatEntryDescription,
  isAudioEntry,
  pruneSelectedIds,
  toggleSelectAllIds,
  toggleSelectedId,
} from "./libraryViewHelpers";
import type { ViewTransitionRect } from "./viewTransition";

export { confirmDelete, confirmDeleteMany, formatEntryDescription, isAudioEntry };

/**
 * Library: the primary home page right under the search bar.
 * Shows active downloads and local materials (filtered live by searchQuery),
 * with a fixed bottom Discover strip and optional multi-select batch toolbar.
 */
export function LibraryView(props: {
  disabled?: () => boolean;
  previewOpen?: () => boolean;
  savedEntries: () => LibraryEntry[];
  activeDownloads?: () => DownloadTaskProgress[];
  searchQuery?: () => string;
  onClearSearch?: () => void;
  discoverItems?: () => DiscoverItem[];
  discoverLoading?: () => boolean;
  onSelectDiscoverItem?: (
    item: DiscoverItem,
    originRect?: ViewTransitionRect | null,
  ) => void;
  onOpenDiscover?: () => void;
  onOpenEntry: (entry: LibraryEntry, originRect?: ViewTransitionRect | null) => void;
  onOpenFolder: (entry: LibraryEntry) => void;
  downloadFolder?: () => string;
  diskSpace?: () => DiskSpaceInfo | null;
  onOpenDownloadFolder?: () => void;
  onDeleteEntry?: (entry: LibraryEntry) => void;
  onDeleteEntries?: (entries: LibraryEntry[]) => void;
  onPauseDownload?: (videoId: string) => void;
  onResumeDownload?: (videoId: string) => void;
  onCancelDownload?: (videoId: string) => void;
  pairedDevices?: () => MirrorDevice[];
  stagedCaptionMap?: () => Record<string, StagedCaptionMeta>;
  backfillBusyIds?: () => Set<string>;
  backfillErrors?: () => Record<string, string>;
  wantBilingualSubtitles?: () => boolean;
  onRefetchSubtitles?: (items: BackfillVideoInput[]) => void;
  registerBeforeMerge?: (
    fn: ((videoId: string, thumbnailUrl: string) => Promise<void>) | null,
  ) => void;
}) {
  const query = () => (props.searchQuery?.() ?? "").trim();
  const isSearching = () => query().length > 0;
  const activeSourceId = signal<string>("local");
  const pairedDevices = () => props.pairedDevices?.() ?? [];
  const activeDevice = (): MirrorDevice | null => {
    const id = activeSourceId();
    if (id === "local") return null;
    return pairedDevices().find((d) => d.id === id) ?? null;
  };
  const isDeviceTab = () => activeDevice() !== null;

  const allDownloads = () => props.activeDownloads?.() ?? [];
  const allEntries = () => completedEntries(props.savedEntries(), allDownloads());
  const downloads = () =>
    isSearching() ? filterActiveDownloads(allDownloads(), query()) : allDownloads();
  const entries = () =>
    isSearching() ? filterLibraryEntries(allEntries(), query()) : allEntries();

  const totalCount = () => {
    const dev = activeDevice();
    if (dev) return (dev.inventory ?? []).length;
    return allEntries().length + allDownloads().length;
  };
  const visibleCount = () => {
    const dev = activeDevice();
    if (dev) return (dev.inventory ?? []).length;
    return entries().length + downloads().length;
  };
  const isEmpty = () => totalCount() === 0;
  const isSearchEmpty = () => isSearching() && visibleCount() === 0;

  const selectionMode = signal(false);
  const selectedIds = signal<Set<string>>(new Set());

  const selectedEntries = () =>
    allEntries().filter((e) => selectedIds().has(e.videoId));
  const selectedDeviceItems = () =>
    (activeDevice()?.inventory ?? []).filter((it) =>
      selectedIds().has(it.videoId),
    );
  const selectedCount = () =>
    isDeviceTab() ? selectedDeviceItems().length : selectedEntries().length;
  const visibleEntryIds = () =>
    isDeviceTab()
      ? (activeDevice()?.inventory ?? []).map((it) => it.videoId)
      : entries().map((e) => e.videoId);
  const allVisibleSelected = () =>
    areAllVisibleSelected(selectedIds(), visibleEntryIds());
  const canDelete = Boolean(props.onDeleteEntries || props.onDeleteEntry);

  const showDiscoverSection = () =>
    !isDeviceTab() && !isSearching() && !selectionMode() && Boolean(props.onOpenDiscover);

  const focusedIndex = signal<number>(-1);
  const merge = createDownloadMergeCoordinator({
    entries,
    isDisabled: props.disabled,
    posterRadius: POSTER_RADIUS,
    registerBeforeMerge: props.registerBeforeMerge,
  });

  const enterSelectionMode = (initialVideoId?: string) => {
    selectionMode.set(true);
    if (initialVideoId) {
      selectedIds.set(new Set([initialVideoId]));
    }
  };

  const exitSelectionMode = () => {
    selectionMode.set(false);
    selectedIds.set(new Set());
  };

  const toggleEntrySelection = (entry: LibraryEntry) => {
    const next = toggleSelectedId(selectedIds(), entry.videoId);
    selectedIds.set(next);
    if (next.size > 0) selectionMode.set(true);
  };

  const toggleVideoIdSelection = (videoId: string) => {
    const next = toggleSelectedId(selectedIds(), videoId);
    selectedIds.set(next);
    if (next.size > 0) selectionMode.set(true);
  };

  // Fall back to local tab if the active paired device is removed.
  effect(() => {
    const id = activeSourceId();
    if (id !== "local" && !pairedDevices().some((d) => d.id === id)) {
      activeSourceId.set("local");
      exitSelectionMode();
    }
  });

  const keysDisabled = () => Boolean(props.disabled?.() || props.previewOpen?.());

  /** X enters or exits multi-select mode without toggling individual items. */
  const toggleSelectionMode = () => {
    if (keysDisabled()) return;
    if (selectionMode()) {
      exitSelectionMode();
      return;
    }
    if (entries().length === 0) return;
    enterSelectionMode();
  };

  /** Space toggles the focused item while selection mode is active. */
  const toggleFocusedInSelectionMode = () => {
    if (keysDisabled()) return;
    if (!selectionMode()) return;
    if (entries().length === 0) return;
    if (focusedIndex() < 0) focusedIndex.set(0);
    const entry = focused();
    if (!entry) return;
    toggleEntrySelection(entry);
  };

  const toggleSelectAll = () => {
    selectedIds.set(toggleSelectAllIds(selectedIds(), visibleEntryIds()));
  };

  // Clamp the keyboard cursor when the list shrinks (deletion, search, refresh).
  effect(() => {
    const len = entries().length;
    const cur = focusedIndex();
    if (len === 0) {
      if (cur !== -1) focusedIndex.set(-1);
    } else if (cur >= len) {
      focusedIndex.set(len - 1);
    }
  });

  // Prune stale selections and exit selection mode if the active list empties.
  effect(() => {
    const ids = isDeviceTab()
      ? (activeDevice()?.inventory ?? []).map((it) => it.videoId)
      : allEntries().map((e) => e.videoId);
    if (ids.length === 0) {
      if (selectionMode()) exitSelectionMode();
      return;
    }
    const cur = selectedIds();
    if (cur.size === 0) return;
    const valid = new Set(ids);
    const pruned = pruneSelectedIds(cur, valid);
    if (pruned.size !== cur.size) {
      selectedIds.set(pruned);
    }
  });

  const requestDelete = async (entry: LibraryEntry) => {
    if (!props.onDeleteEntry && !props.onDeleteEntries) return;
    if (!(await confirmDelete(entry))) return;
    if (props.onDeleteEntry) props.onDeleteEntry(entry);
    else props.onDeleteEntries?.([entry]);
  };

  const requestBatchDelete = async () => {
    const targets = selectedEntries();
    if (targets.length === 0 || !canDelete) return;
    if (!(await confirmDeleteMany(targets))) return;
    if (props.onDeleteEntries) {
      props.onDeleteEntries(targets);
    } else if (props.onDeleteEntry) {
      for (const item of targets) props.onDeleteEntry(item);
    }
    exitSelectionMode();
  };

  const libraryMenuItems = (entry: LibraryEntry) =>
    buildLibraryContextMenu({
      entry,
      selectionMode: selectionMode(),
      checked: selectedIds().has(entry.videoId),
      selectedCount: selectedCount(),
      allVisibleSelected: allVisibleSelected(),
      canDelete,
      onPlay: () => props.onOpenEntry(entry),
      onOpenFolder: () => props.onOpenFolder(entry),
      onCopyLink: () => void copyUrlWithToast(entry.url),
      onRefetchSubtitles: props.onRefetchSubtitles
        ? () =>
            props.onRefetchSubtitles?.([
              { videoId: entry.videoId, url: entry.url, title: entry.title },
            ])
        : undefined,
      onRefetchSelectedSubtitles: props.onRefetchSubtitles
        ? () => {
            const targets = selectedEntries().map((e) => ({
              videoId: e.videoId,
              url: e.url,
              title: e.title,
            }));
            if (targets.length > 0) props.onRefetchSubtitles?.(targets);
            exitSelectionMode();
          }
        : undefined,
      onEnterSelect: () => enterSelectionMode(entry.videoId),
      onToggleItemSelect: () => toggleEntrySelection(entry),
      onToggleSelectAll: toggleSelectAll,
      onDeleteItem: () => void requestDelete(entry),
      onDeleteSelected: () => void requestBatchDelete(),
    });

  /** The focused entry, after clamping; null on an empty list. */
  const focused = (): LibraryEntry | null => {
    const list = entries();
    if (list.length === 0) return null;
    let cur = focusedIndex();
    if (cur >= list.length) {
      cur = list.length - 1;
      focusedIndex.set(cur);
    }
    return cur >= 0 ? list[cur] : null;
  };

  const move = (step: 1 | -1) => {
    if (keysDisabled()) return;
    const len = entries().length;
    if (len === 0) {
      if (focusedIndex() !== -1) focusedIndex.set(-1);
      return;
    }
    const cur = Math.min(focusedIndex(), len - 1);
    if (cur < 0) {
      focusedIndex.set(step === 1 ? 0 : len - 1);
    } else {
      focusedIndex.set((cur + step + len) % len);
    }
  };

  const withFocused = (fn: (entry: LibraryEntry) => void) => () => {
    if (keysDisabled()) return;
    const entry = focused();
    if (entry) fn(entry);
  };

  keymap.bind(
    {
      down: () => move(1),
      right: () => move(1),
      up: () => move(-1),
      left: () => move(-1),
      enter: withFocused((e) => props.onOpenEntry(e)),
      x: toggleSelectionMode,
      space: toggleFocusedInSelectionMode,
      o: () => {
        if (keysDisabled()) return;
        if (selectionMode()) {
          const selected = selectedEntries();
          if (selected.length === 1 && selected[0]) {
            props.onOpenFolder(selected[0]);
          }
          return;
        }
        const entry = focused();
        if (entry) props.onOpenFolder(entry);
      },
      delete: () => {
        if (keysDisabled()) return;
        if (selectionMode()) {
          void requestBatchDelete();
          return;
        }
        const entry = focused();
        if (entry) void requestDelete(entry);
      },
      backspace: () => {
        if (keysDisabled()) return;
        if (selectionMode()) {
          void requestBatchDelete();
          return;
        }
        const entry = focused();
        if (entry) void requestDelete(entry);
      },
      a: () => {
        if (keysDisabled() || !selectionMode()) return;
        toggleSelectAll();
      },
      "mod+a": () => {
        if (keysDisabled() || !selectionMode()) return;
        toggleSelectAll();
      },
      escape: () => {
        if (keysDisabled()) return;
        if (selectionMode()) exitSelectionMode();
      },
    },
    { when: "notEditing" },
  );

  const discoverSection = (
    <LibraryDiscoverStrip
      visible={showDiscoverSection}
      items={() => props.discoverItems?.() ?? []}
      loading={() => Boolean(props.discoverLoading?.())}
      savedEntries={props.savedEntries}
      activeDownloads={allDownloads}
      onSelectItem={props.onSelectDiscoverItem}
      onOpenDiscover={props.onOpenDiscover}
      onOpenFolder={props.onOpenFolder}
    />
  );

  const libraryHeader = (
    <LibraryHeader
      visibleCount={visibleCount}
      totalCount={totalCount}
      isSearching={isSearching}
      canSelect={() => visibleEntryIds().length > 0}
      selectionMode={selectionMode}
      allSelected={allVisibleSelected}
      onToggleSelectionMode={() => {
        if (selectionMode()) exitSelectionMode();
        else enterSelectionMode();
      }}
      onToggleSelectAll={toggleSelectAll}
      downloadFolder={props.downloadFolder}
      diskSpace={props.diskSpace}
      onOpenDownloadFolder={props.onOpenDownloadFolder}
      devices={pairedDevices}
      activeSourceId={activeSourceId}
      onSelectSource={(id) => {
        if (id !== activeSourceId()) {
          activeSourceId.set(id);
          exitSelectionMode();
        }
      }}
    />
  );

  return (
    <View class="relative min-h-0 flex-1 flex-col">
      <If when={isDeviceTab()}>
        <Scroll class="min-h-0 flex-1">
          <View
            class={`mx-auto w-full max-w-[1440px] flex-col gap-3 px-4 pt-2 ${
              selectionMode() ? "pb-24" : "pb-6"
            }`}
          >
            {libraryHeader}
            <DeviceLibraryView
              device={() => activeDevice()!}
              searchQuery={query}
              wantBilingual={() => props.wantBilingualSubtitles?.() ?? true}
              stagedMap={() => props.stagedCaptionMap?.() ?? {}}
              busyVideoIds={() => props.backfillBusyIds?.() ?? new Set()}
              errorByVideoId={() => props.backfillErrors?.() ?? {}}
              selectionMode={selectionMode}
              selectedIds={selectedIds}
              onToggleSelect={toggleVideoIdSelection}
              onEnterSelect={(vid) => enterSelectionMode(vid)}
              onRefetchItems={(items) =>
                props.onRefetchSubtitles?.(
                  items.map((it) => ({
                    videoId: it.videoId,
                    url: it.url,
                    title: it.title,
                  })),
                )
              }
            />
          </View>
        </Scroll>
      </If>

      <If when={!isDeviceTab() && visibleCount() > 0}>
        <Scroll class="min-h-0 flex-1">
          <View
            class={`mx-auto w-full max-w-[1440px] flex-col gap-3 px-4 pt-2 ${
              selectionMode() ? "pb-24" : "pb-6"
            }`}
          >
            {libraryHeader}

            <ActiveDownloadsSection
              tasks={downloads}
              onPause={props.onPauseDownload}
              onResume={props.onResumeDownload}
              onCancel={props.onCancelDownload}
              onThumbnailRef={merge.setDownloadThumbRef}
            />

            <If when={entries().length > 0}>
              <View style={POSTER_GRID_STYLE}>
                <Each of={entries()} key={(entry) => entry.videoId}>
                  {(entry, index) => (
                    <LibraryCard
                      entry={entry()}
                      selected={focusedIndex() === index()}
                      selectionMode={selectionMode()}
                      checked={selectedIds().has(entry().videoId)}
                      mergePhase={merge.cardMergePhase(entry().videoId)}
                      onPosterRef={(node) =>
                        merge.setCardPosterRef(entry().videoId, node)
                      }
                      onOpen={props.onOpenEntry}
                      onToggleSelect={toggleEntrySelection}
                      menuItems={() => libraryMenuItems(entry())}
                    />
                  )}
                </Each>
              </View>
            </If>
          </View>
        </Scroll>
      </If>

      <If when={!isDeviceTab() && visibleCount() === 0}>
        <View class="mx-auto min-h-0 w-full max-w-[1440px] flex-1 flex-col px-4 pt-2 pb-4">
          {libraryHeader}

          <View class="flex-1 items-center justify-center">
            <If when={isSearchEmpty()}>
              <View class="items-center justify-center gap-2.5">
                <Icon name="search" size={22} tone="muted-foreground" />
                <Text class="text-center text-sm font-medium text-foreground">
                  {shellT().librarySearchEmpty(query())}
                </Text>
                <If when={Boolean(props.onClearSearch)}>
                  <Button
                    onPress={() => props.onClearSearch?.()}
                    class="mt-1 rounded-md border border-line px-3 py-1.5 transition hover:bg-well active:bg-accent"
                    accessibilityLabel={shellT().clearSearch}
                  >
                    <Text class="text-xs font-medium text-foreground">
                      {shellT().clearSearch}
                    </Text>
                  </Button>
                </If>
              </View>
            </If>

            <If when={isEmpty() && !isSearching()}>
              <View class="items-center justify-center gap-2">
                <Icon name="download" size={24} tone="muted-foreground" />
                <Text class="text-center text-sm font-medium text-foreground">
                  {shellT().libraryEmpty}
                </Text>
                <Text class="text-center text-xs text-muted-foreground">
                  {shellT().libraryEmptyHint}
                </Text>
              </View>
            </If>
          </View>
        </View>
      </If>

      {discoverSection}

      <DownloadMergeOverlay flights={merge.flights} />

      <If when={selectionMode()}>
        <LibraryBatchBar
          selectedCount={selectedCount}
          canDelete={!isDeviceTab() && canDelete}
          onOpenFolder={
            isDeviceTab()
              ? undefined
              : () => {
                  const single = selectedEntries()[0];
                  if (single) props.onOpenFolder(single);
                }
          }
          onRefetchSubtitles={
            props.onRefetchSubtitles
              ? () => {
                  const targets = isDeviceTab()
                    ? selectedDeviceItems().map((it) => ({
                        videoId: it.videoId,
                        url: it.url,
                        title: it.title,
                      }))
                    : selectedEntries().map((e) => ({
                        videoId: e.videoId,
                        url: e.url,
                        title: e.title,
                      }));
                  if (targets.length > 0) props.onRefetchSubtitles?.(targets);
                  exitSelectionMode();
                }
              : undefined
          }
          refetching={() => (props.backfillBusyIds?.().size ?? 0) > 0}
          onDeleteSelected={() => void requestBatchDelete()}
          onExit={exitSelectionMode}
        />
      </If>
    </View>
  );
}
