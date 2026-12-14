import { Scroll, signal, Text, View, type ScrollRef } from "nsh";
import { Button, Scrollbar } from "nsh/base";
import type { DownloadTaskProgress, LibraryEntry } from "../library/types";
import { Icon } from "../ui/Icon";
import { shellT } from "../ui/shellI18n";
import {
  DISCOVER_STRIP_SKELETON_COUNT,
  DiscoverCard,
  DiscoverCardSkeleton,
} from "./discover/DiscoverCard";
import type { DiscoverItem } from "./discover/types";
import { buildDiscoverContextMenu, copyUrlWithToast } from "./libraryMenus";
import type { ViewTransitionRect } from "./viewTransition";

const DISCOVER_PREVIEW_LIMIT = 12;

/** Bottom Discover horizontal strip rendered on the Library page. */
export function LibraryDiscoverStrip(props: {
  visible: () => boolean;
  items: () => DiscoverItem[];
  loading: () => boolean;
  savedEntries: () => LibraryEntry[];
  activeDownloads: () => DownloadTaskProgress[];
  onSelectItem?: (item: DiscoverItem, originRect?: ViewTransitionRect | null) => void;
  onOpenDiscover?: () => void;
  onOpenFolder: (entry: LibraryEntry) => void;
}) {
  const scrollRef = signal<ScrollRef | null>(null);
  const preview = (): DiscoverItem[] =>
    props.items().slice(0, DISCOVER_PREVIEW_LIMIT);
  const downloadedIds = () =>
    new Set(props.savedEntries().map((e) => e.videoId));
  const downloadFor = (videoId: string) =>
    props.activeDownloads().find((d) => d.videoId === videoId) ?? null;

  const menuItems = (item: DiscoverItem) => {
    const existing =
      props
        .savedEntries()
        .find((e) => e.videoId === item.videoId && e.state === "ready") ?? null;
    return buildDiscoverContextMenu({
      item,
      downloadedEntry: existing,
      onOpen: () => props.onSelectItem?.(item),
      onOpenFolder: existing ? () => props.onOpenFolder(existing) : undefined,
      onCopyLink: () => void copyUrlWithToast(item.url),
    });
  };

  return (
    <If when={props.visible()}>
      <View class="shrink-0 border-t border-line/60 bg-background">
        <View class="mx-auto w-full max-w-[1440px] gap-3 px-4 pt-3.5 pb-4">
          <View class="flex-row items-center justify-between gap-2 px-1">
            <View class="flex-row items-center gap-2">
              <Icon name="compass" size={14} tone="muted-foreground" />
              <Text class="text-xs font-semibold text-muted-foreground">
                {shellT().discover}
              </Text>
              <Text class="hidden text-xs text-dim sm:flex">
                · {shellT().discoverSectionHint}
              </Text>
            </View>
            <Button
              onPress={() => props.onOpenDiscover?.()}
              class="flex-row items-center gap-1 rounded-md px-2 py-1 transition hover:bg-well active:bg-accent"
              accessibilityLabel={shellT().browseDiscover}
            >
              <Text class="text-xs font-medium text-muted-foreground">
                {shellT().browseDiscover}
              </Text>
              <Icon name="chevron-right" size={12} tone="muted-foreground" />
            </Button>
          </View>

          <If when={props.loading() && preview().length === 0}>
            <View
              class="w-full overflow-hidden"
              style={{ height: 184 }}
              accessibilityLabel={shellT().discoverLoading}
            >
              <View class="flex-row gap-3">
                {Array.from({ length: DISCOVER_STRIP_SKELETON_COUNT }, () => (
                  <View class="w-[220px] shrink-0">
                    <DiscoverCardSkeleton />
                  </View>
                ))}
              </View>
            </View>
          </If>

          <If when={preview().length > 0 && Boolean(props.onSelectItem)}>
            <View class="w-full gap-1.5">
              <Scroll
                ref={(node) => scrollRef.set(node)}
                horizontal
                scrollbar={false}
                class="w-full"
                style={{ height: 184 }}
              >
                <View class="flex-row gap-3">
                  {preview().map((item) => (
                    <View class="w-[220px] shrink-0">
                      <DiscoverCard
                        item={item}
                        onPress={(it, rect) => props.onSelectItem?.(it, rect)}
                        menuItems={() => menuItems(item)}
                        isDownloaded={() => downloadedIds().has(item.videoId)}
                        download={() => downloadFor(item.videoId)}
                      />
                    </View>
                  ))}
                </View>
              </Scroll>

              <If when={Boolean(scrollRef())}>
                <Scrollbar
                  scroll={scrollRef()!}
                  axis="horizontal"
                  mode="always"
                  class="h-2.5 w-full rounded-full bg-well/60 p-0.5"
                  thumbClass="h-full rounded-full bg-dim/70 transition hover:bg-muted-foreground active:bg-foreground/70"
                  accessibilityLabel="Scroll Discover items horizontally"
                />
              </If>
            </View>
          </If>
        </View>
      </View>
    </If>
  );
}
