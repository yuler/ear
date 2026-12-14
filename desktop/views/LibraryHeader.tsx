import { Text, View } from "nsh";
import { Button } from "nsh/base";
import {
  displayDownloadPath,
  formatDiskSize,
  type DiskSpaceInfo,
} from "../library/storage";
import type { MirrorDevice } from "../mirror/service";
import { AppTooltip } from "../ui/AppTooltip";
import { Icon } from "../ui/Icon";
import { shellT } from "../ui/shellI18n";
import { formatKeystroke } from "../ui/shortcuts";

function ShortcutHint(props: { keys: string; active?: boolean }) {
  return (
    <View
      class={`rounded border px-1 py-0.5 ${
        props.active
          ? "border-brand/35 bg-brand/10"
          : "border-line/80 bg-background/60"
      }`}
    >
      <Text
        class={`font-mono text-[10px] leading-none ${
          props.active ? "text-brand" : "text-dim"
        }`}
      >
        {formatKeystroke(props.keys)}
      </Text>
    </View>
  );
}

/**
 * Compact Library section bar: title + count, an icon+shortcut multi-select
 * toggle right beside Library, Select All / Deselect All while multi-select
 * is active, and the download folder + remaining disk space tightly below.
 */
export function LibraryHeader(props: {
  visibleCount: () => number;
  totalCount: () => number;
  isSearching: () => boolean;
  canSelect: () => boolean;
  selectionMode: () => boolean;
  allSelected: () => boolean;
  onToggleSelectionMode: () => void;
  onToggleSelectAll: () => void;
  downloadFolder?: () => string;
  diskSpace?: () => DiskSpaceInfo | null;
  onOpenDownloadFolder?: () => void;
  devices?: () => MirrorDevice[];
  activeSourceId?: () => string;
  onSelectSource?: (sourceId: string) => void;
}) {
  const pairedDevices = () => props.devices?.() ?? [];
  const activeSource = () => props.activeSourceId?.() ?? "local";
  const isLocalSource = () => activeSource() === "local";
  const downloadPath = () => (props.downloadFolder?.() ?? "").trim();
  const diskSummary = () => {
    const info = props.diskSpace?.();
    if (!info || info.totalBytes <= 0) return "";
    const avail = formatDiskSize(info.availableBytes);
    const total = formatDiskSize(info.totalBytes);
    if (!avail || !total) return "";
    return shellT().diskSpaceSummary(avail, total);
  };

  return (
    <View class="shrink-0 flex-col gap-0.5 px-1">
      <View class="flex-row flex-wrap items-center gap-2">
        <View class="flex-row items-center gap-1.5">
          <Text class="text-sm font-semibold text-foreground">
            {shellT().library}
          </Text>
          <Text class="font-mono text-xs tabular-nums text-dim">
            {props.isSearching()
              ? `${props.visibleCount()} / ${props.totalCount()}`
              : `${props.totalCount()}`}
          </Text>
        </View>

        <If when={pairedDevices().length > 0 && Boolean(props.onSelectSource)}>
          <View class="flex-row items-center gap-1 rounded-lg border border-line/80 bg-well/60 p-0.5">
            <Button
              onPress={() => props.onSelectSource?.("local")}
              selected={isLocalSource()}
              class={`rounded-md px-2 py-0.5 transition ${
                isLocalSource()
                  ? "bg-background shadow-xs"
                  : "hover:bg-background/40"
              }`}
              accessibilityLabel={shellT().localSource}
            >
              <Text
                class={`text-[11px] font-medium ${
                  isLocalSource() ? "text-foreground" : "text-muted-foreground"
                }`}
              >
                {shellT().localSource}
              </Text>
            </Button>
            <Each of={pairedDevices()} key={(device) => device.id}>
              {(device) => {
                const active = () => activeSource() === device().id;
                return (
                  <Button
                    onPress={() => props.onSelectSource?.(device().id)}
                    selected={active()}
                    class={`flex-row items-center gap-1.5 rounded-md px-2 py-0.5 transition ${
                      active()
                        ? "bg-background shadow-xs"
                        : "hover:bg-background/40"
                    }`}
                    accessibilityLabel={device().name}
                  >
                    <View
                      class={`h-1.5 w-1.5 rounded-full ${
                        device().online ? "bg-ready" : "bg-dim/60"
                      }`}
                    />
                    <Text
                      class={`text-[11px] font-medium ${
                        active() ? "text-foreground" : "text-muted-foreground"
                      }`}
                    >
                      {device().name}
                    </Text>
                  </Button>
                );
              }}
            </Each>
          </View>
        </If>

        <If when={props.canSelect() || props.selectionMode()}>
          <Button
            onPress={props.onToggleSelectionMode}
            selected={props.selectionMode()}
            class={`flex-row items-center gap-1 rounded-md border px-1.5 py-0.5 transition ${
              props.selectionMode()
                ? "border-brand/50 bg-brand-soft hover:opacity-90"
                : "border-line/80 bg-well/50 hover:bg-well active:bg-accent"
            }`}
            accessibilityLabel={
              props.selectionMode() ? shellT().done : shellT().multiSelect
            }
            tooltip={
              <AppTooltip
                label={
                  props.selectionMode()
                    ? shellT().exitSelectMode
                    : shellT().multiSelect
                }
              />
            }
          >
            <Icon
              name="list-checks"
              size={12}
              tone={props.selectionMode() ? "brand" : "muted-foreground"}
            />
            <ShortcutHint keys="x" active={props.selectionMode()} />
          </Button>
        </If>

        <If when={props.selectionMode()}>
          <Button
            onPress={props.onToggleSelectAll}
            selected={props.allSelected()}
            class={`flex-row items-center gap-1.5 rounded-md border px-2 py-0.5 transition ${
              props.allSelected()
                ? "border-brand/50 bg-brand-soft hover:opacity-90"
                : "border-line/80 bg-well/50 hover:bg-well active:bg-accent"
            }`}
            accessibilityLabel={
              props.allSelected() ? shellT().deselectAll : shellT().selectAll
            }
          >
            <Text
              class={`text-[11px] font-medium leading-tight ${
                props.allSelected() ? "text-brand" : "text-foreground"
              }`}
            >
              {props.allSelected() ? shellT().deselectAll : shellT().selectAll}
            </Text>
            <ShortcutHint keys="a" active={props.allSelected()} />
          </Button>
        </If>
      </View>

      <If when={isLocalSource() && Boolean(downloadPath())}>
        <View class="flex-row flex-wrap items-center gap-1.5">
          <Button
            onPress={() => props.onOpenDownloadFolder?.()}
            disabled={!props.onOpenDownloadFolder}
            class="-ml-1 min-w-0 shrink flex-row items-center gap-1.5 rounded px-1 py-0.5 transition hover:bg-well/70 active:bg-accent"
            accessibilityLabel={shellT().openDownloadFolder}
            tooltip={
              <AppTooltip
                label={downloadPath()}
                mono
                placement="bottom"
                align="start"
              />
            }
          >
            <Icon name="folder" size={11} tone="dim" />
            <Text class="min-w-0 truncate font-mono text-[11px] text-dim">
              {displayDownloadPath(downloadPath())}
            </Text>
          </Button>
          <If when={Boolean(diskSummary())}>
            <Text class="text-[11px] text-dim/60">·</Text>
            <Text class="shrink-0 font-mono text-[11px] tabular-nums text-dim">
              {diskSummary()}
            </Text>
          </If>
        </View>
      </If>
    </View>
  );
}
