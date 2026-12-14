import { Image, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import {
  deviceVideoNeedsSubtitles,
  resolveDeviceVideoSubtitleStatus,
  type StagedCaptionMeta,
  type SubtitleStatusKind,
} from "../library/backfillSubtitles";
import type { MirrorDevice, MirrorDeviceVideo } from "../mirror/service";
import { ActionContextMenu } from "../ui/ActionContextMenu";
import { Icon } from "../ui/Icon";
import { shellT } from "../ui/shellI18n";
import { videoPosterUrl } from "../youtube/parse";
import { libraryCardChrome, POSTER_GRID_STYLE } from "./LibraryCards";
import { copyUrlWithToast } from "./libraryMenus";
import { formatDuration } from "./libraryViewHelpers";

function subtitleBadgeStyle(status: SubtitleStatusKind): {
  label: string;
  bg: string;
  text: string;
} {
  const t = shellT();
  switch (status) {
    case "bilingual":
      return {
        label: t.subtitleStatusBilingual,
        bg: "bg-ready-soft",
        text: "text-ready",
      };
    case "pending_sync":
      return {
        label: t.subtitleStatusPendingSync,
        bg: "bg-brand-soft",
        text: "text-brand",
      };
    case "single":
      return {
        label: t.subtitleStatusSingle,
        bg: "bg-well",
        text: "text-muted-foreground",
      };
    case "none":
    default:
      return {
        label: t.subtitleStatusNone,
        bg: "bg-danger-soft",
        text: "text-danger",
      };
  }
}

export function filterDeviceVideos(
  items: readonly MirrorDeviceVideo[],
  query: string,
  onlyMissing: boolean,
  stagedMap: Record<string, StagedCaptionMeta>,
  wantBilingual: boolean,
): MirrorDeviceVideo[] {
  const q = query.trim().toLowerCase();
  return items.filter((item) => {
    if (
      onlyMissing &&
      !deviceVideoNeedsSubtitles(item, stagedMap[item.videoId], wantBilingual)
    ) {
      return false;
    }
    if (!q) return true;
    return (
      item.title.toLowerCase().includes(q) ||
      item.videoId.toLowerCase().includes(q) ||
      (item.subtitleLabel ?? "").toLowerCase().includes(q) ||
      (item.secondarySubtitleLabel ?? "").toLowerCase().includes(q)
    );
  });
}

function DeviceVideoCard(props: {
  item: MirrorDeviceVideo;
  stagedMeta: StagedCaptionMeta | null;
  busy: boolean;
  errorText: string | null;
  selectionMode: boolean;
  checked: boolean;
  onToggleSelect: (videoId: string) => void;
  onRefetch: (item: MirrorDeviceVideo) => void;
  onEnterSelect: (videoId: string) => void;
}) {
  const t = shellT;
  const status = () =>
    resolveDeviceVideoSubtitleStatus(props.item, props.stagedMeta);
  const badge = () => subtitleBadgeStyle(status());
  const duration = () => formatDuration(props.item.durationMs ?? null);
  const watchUrl = () =>
    props.item.url?.trim() ||
    `https://www.youtube.com/watch?v=${props.item.videoId}`;

  const card = (
    <View
      class={libraryCardChrome(
        Boolean(props.selectionMode && props.checked),
        false,
        false,
      )}
    >
      <Button
        onPress={() => {
          if (props.selectionMode) {
            props.onToggleSelect(props.item.videoId);
          } else if (!props.busy) {
            props.onRefetch(props.item);
          }
        }}
        class="w-full flex-col gap-2 p-1.5 text-left"
        accessibilityLabel={props.item.title}
      >
        <View class="relative aspect-video w-full overflow-hidden rounded-lg bg-well">
          <Image
            src={videoPosterUrl(
              props.item.videoId,
              props.item.thumbnailUrl,
              null,
            )}
            class="h-full w-full object-cover"
          />
          <View
            class={`absolute top-1.5 left-1.5 rounded-md px-1.5 py-0.5 ${badge().bg}`}
          >
            <Text class={`text-[10px] font-semibold ${badge().text}`}>
              {badge().label}
            </Text>
          </View>
          <If when={props.busy}>
            <View class="absolute inset-0 items-center justify-center bg-black/55">
              <View class="flex-row items-center gap-1.5 rounded-full bg-black/80 px-2.5 py-1">
                <Icon
                  name="loader"
                  size={12}
                  color="#ffffff"
                  class="animate-spin"
                />
                <Text class="text-[11px] font-medium text-white">
                  {t().refetchingSubtitles}
                </Text>
              </View>
            </View>
          </If>
          <If when={Boolean(duration())}>
            <View class="absolute right-1.5 bottom-1.5 rounded bg-black/75 px-1.5 py-0.5">
              <Text class="font-mono text-[11px] tabular-nums text-white">
                {duration()}
              </Text>
            </View>
          </If>
        </View>

        <View class="min-w-0 gap-1 px-0.5">
          <Text class="line-clamp-2 text-sm font-medium leading-snug text-foreground">
            {props.item.title}
          </Text>
          <View class="flex-row items-center justify-between gap-2">
            <Text class="min-w-0 flex-1 truncate text-[11px] text-muted-foreground">
              {[props.item.subtitleLabel, props.item.secondarySubtitleLabel]
                .filter(Boolean)
                .join(" · ") || t().subtitleStatusNone}
            </Text>
            <If when={!props.selectionMode && !props.busy}>
              <View class="shrink-0 rounded-md border border-line/80 bg-well/80 px-1.5 py-0.5">
                <Text class="text-[10px] font-medium text-foreground">
                  {t().refetchSubtitles}
                </Text>
              </View>
            </If>
          </View>
          <If when={Boolean(props.errorText)}>
            <Text class="truncate text-[11px] text-danger">
              {props.errorText}
            </Text>
          </If>
        </View>
      </Button>

      <If when={props.selectionMode}>
        <View
          class={`pointer-events-none absolute top-3 right-3 h-5 w-5 items-center justify-center rounded-full border ${
            props.checked
              ? "border-brand bg-brand"
              : "border-white/80 bg-black/45"
          }`}
        >
          <If when={props.checked}>
            <Icon name="check" size={12} color="#ffffff" />
          </If>
        </View>
      </If>
    </View>
  );

  return (
    <ActionContextMenu
      trigger={card}
      items={() => [
        {
          label: t().refetchSubtitles,
          icon: "subtitles",
          onSelect: () => props.onRefetch(props.item),
        },
        {
          label: t().copyLink,
          icon: "link",
          onSelect: () => void copyUrlWithToast(watchUrl()),
        },
        { type: "separator" },
        {
          label: props.selectionMode
            ? props.checked
              ? t().deselectItem
              : t().selectItem
            : t().multiSelect,
          icon: "list-checks",
          onSelect: () =>
            props.selectionMode
              ? props.onToggleSelect(props.item.videoId)
              : props.onEnterSelect(props.item.videoId),
        },
      ]}
    />
  );
}

/** Paired iOS device video list inside the Library page for subtitle backfill. */
export function DeviceLibraryView(props: {
  device: () => MirrorDevice;
  searchQuery: () => string;
  wantBilingual: () => boolean;
  stagedMap: () => Record<string, StagedCaptionMeta>;
  busyVideoIds: () => Set<string>;
  errorByVideoId: () => Record<string, string>;
  selectionMode: () => boolean;
  selectedIds: () => Set<string>;
  onToggleSelect: (videoId: string) => void;
  onEnterSelect: (videoId: string) => void;
  onRefetchItems: (items: MirrorDeviceVideo[]) => void;
}) {
  const t = shellT;
  const onlyMissing = signal(false);

  const allItems = () => props.device().inventory ?? [];
  const missingItems = () =>
    allItems().filter((it) =>
      deviceVideoNeedsSubtitles(
        it,
        props.stagedMap()[it.videoId],
        props.wantBilingual(),
      ),
    );
  const visibleItems = () =>
    filterDeviceVideos(
      allItems(),
      props.searchQuery(),
      onlyMissing(),
      props.stagedMap(),
      props.wantBilingual(),
    );
  const anyBusy = () => props.busyVideoIds().size > 0;

  return (
    <View class="flex-col gap-3">
      {/* Device status + filter + one-click fill missing bar */}
      <View class="flex-row flex-wrap items-center justify-between gap-2 rounded-xl border border-line/80 bg-well/50 px-3 py-2">
        <View class="min-w-0 flex-1 flex-row flex-wrap items-center gap-2">
          <View
            class={`rounded-full px-2 py-0.5 ${
              props.device().online
                ? "bg-ready-soft text-ready"
                : "bg-well text-muted-foreground"
            }`}
          >
            <Text class="text-[10px] font-semibold">
              {props.device().online ? t().deviceOnline : t().deviceOffline}
            </Text>
          </View>
          <If when={!props.device().online}>
            <Text class="text-[11px] text-muted-foreground">
              {t().deviceOfflineHint}
            </Text>
          </If>
        </View>

        <View class="flex-row items-center gap-2">
          <Button
            onPress={() => onlyMissing.set(!onlyMissing())}
            selected={onlyMissing()}
            class={`flex-row items-center gap-1.5 rounded-lg border px-2.5 py-1 transition ${
              onlyMissing()
                ? "border-brand/50 bg-brand-soft"
                : "border-line bg-background hover:bg-well"
            }`}
          >
            <Text
              class={`text-[11px] font-medium ${
                onlyMissing() ? "text-brand" : "text-foreground"
              }`}
            >
              {t().onlyMissingSubtitles} ({missingItems().length})
            </Text>
          </Button>

          <If when={missingItems().length > 0}>
            <Button
              disabled={anyBusy()}
              onPress={() => props.onRefetchItems(missingItems())}
              class={`flex-row items-center gap-1.5 rounded-lg bg-brand px-2.5 py-1 transition ${
                anyBusy() ? "opacity-50" : "hover:opacity-90 active:opacity-80"
              }`}
            >
              <Icon
                name={anyBusy() ? "loader" : "subtitles"}
                size={12}
                color="#ffffff"
                class={anyBusy() ? "animate-spin" : ""}
              />
              <Text class="text-[11px] font-semibold text-brand-foreground">
                {anyBusy()
                  ? t().refetchingSubtitles
                  : t().backfillMissingSubtitles(missingItems().length)}
              </Text>
            </Button>
          </If>
        </View>
      </View>

      <If when={allItems().length === 0}>
        <View class="items-center justify-center gap-1.5 py-16">
          <Text class="text-sm font-medium text-foreground">
            {t().deviceEmpty}
          </Text>
          <Text class="text-xs text-muted-foreground">
            {t().deviceEmptyHint}
          </Text>
        </View>
      </If>

      <If when={allItems().length > 0 && visibleItems().length === 0}>
        <View class="items-center justify-center gap-1.5 py-16">
          <Text class="text-sm font-medium text-foreground">
            {onlyMissing() && !props.searchQuery().trim()
              ? t().noMissingSubtitles
              : t().librarySearchEmpty(props.searchQuery().trim())}
          </Text>
        </View>
      </If>

      <If when={visibleItems().length > 0}>
        <View style={POSTER_GRID_STYLE}>
          <Each of={visibleItems()} key={(item) => item.videoId}>
            {(item) => (
              <DeviceVideoCard
                item={item()}
                stagedMeta={props.stagedMap()[item().videoId] ?? null}
                busy={props.busyVideoIds().has(item().videoId)}
                errorText={props.errorByVideoId()[item().videoId] ?? null}
                selectionMode={props.selectionMode()}
                checked={props.selectedIds().has(item().videoId)}
                onToggleSelect={props.onToggleSelect}
                onEnterSelect={props.onEnterSelect}
                onRefetch={(it) => props.onRefetchItems([it])}
              />
            )}
          </Each>
        </View>
      </If>
    </View>
  );
}
