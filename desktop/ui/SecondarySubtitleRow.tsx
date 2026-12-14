import { Text, View } from "nsh";
import { Button, Select } from "nsh/base";
import { resolveDefaultSecondaryLang } from "../store";
import { captionTrackId } from "../youtube/parse";
import {
  buildSecondaryTrackOptions,
  SECONDARY_TRACK_NONE,
  secondaryTrackShortLabel,
} from "../youtube/secondaryTracks";
import type { CaptionTrack } from "../youtube/types";
import { settings } from "./settings";
import { shellT } from "./shellI18n";

/**
 * Compact secondary subtitle picker row inside ClipboardCard:
 * auto-pairs native manual > YouTube tlang machine translation, or lets the user switch / turn off.
 */
export function SecondarySubtitleRow(props: {
  tracks: () => readonly CaptionTrack[];
  primaryTrack: () => CaptionTrack | null;
  selectedSecondaryTrackId?: () => string;
  onSelectSecondaryTrack: (trackId: string) => void;
}) {
  const secondaryOptions = () =>
    buildSecondaryTrackOptions(
      props.tracks(),
      props.primaryTrack(),
      resolveDefaultSecondaryLang(settings()),
      props.selectedSecondaryTrackId?.() ?? null,
    );

  const activeSecondaryId = () =>
    props.selectedSecondaryTrackId?.() ?? secondaryOptions().defaultSelection.trackId;

  const secondaryOverflowItems = () =>
    secondaryOptions().overflow.map((track) => ({
      value: captionTrackId(track),
      title: secondaryTrackShortLabel(track, {
        manual: shellT().manual,
        translated: shellT().translated,
        auto: shellT().auto,
      }),
    }));

  const secondaryHint = (): string => {
    const selId = activeSecondaryId();
    const st = shellT();
    if (selId === SECONDARY_TRACK_NONE) return st.secondaryHintNone;
    if (selId.startsWith("tlang:")) return st.secondaryHintTlang;
    const def = secondaryOptions().defaultSelection;
    if (def.trackId === selId && def.reason === "manual") {
      return st.secondaryHintManual;
    }
    return "";
  };

  return (
    <View class="flex-row items-start gap-2">
      <Text class="w-[5.5rem] shrink-0 pt-1 font-mono text-[11px] uppercase tracking-wider text-dim">
        {shellT().secondarySubtitle}
      </Text>
      <View class="min-w-0 flex-1 flex-row flex-wrap items-center gap-1.5">
        {secondaryOptions().inline.map((track) => {
          const id = captionTrackId(track);
          const selected = () => activeSecondaryId() === id;
          const label = secondaryTrackShortLabel(track, {
            manual: shellT().manual,
            translated: shellT().translated,
            auto: shellT().auto,
          });
          return (
            <Button
              onPress={() => props.onSelectSecondaryTrack(id)}
              class={`shrink-0 flex-row items-center gap-1.5 rounded-md border px-2.5 py-1 transition ${
                selected()
                  ? "border-emerald-500/45 bg-emerald-500/12"
                  : "border-line bg-well hover:bg-accent active:bg-accent"
              }`}
            >
              <If when={selected()}>
                <View class="h-1.5 w-1.5 rounded-full bg-emerald-500" />
              </If>
              <Text
                class={`text-xs ${
                  selected()
                    ? "font-semibold text-emerald-600 dark:text-emerald-400"
                    : "text-muted-foreground"
                }`}
              >
                {label}
              </Text>
            </Button>
          );
        })}

        <Button
          onPress={() => props.onSelectSecondaryTrack(SECONDARY_TRACK_NONE)}
          class={`shrink-0 flex-row items-center rounded-md border px-2.5 py-1 transition ${
            activeSecondaryId() === SECONDARY_TRACK_NONE
              ? "border-brand/45 bg-brand-soft"
              : "border-line bg-well hover:bg-accent active:bg-accent"
          }`}
        >
          <Text
            class={`text-xs ${
              activeSecondaryId() === SECONDARY_TRACK_NONE
                ? "font-semibold text-brand"
                : "text-muted-foreground"
            }`}
          >
            {shellT().secondaryNone}
          </Text>
        </Button>

        <If when={secondaryOverflowItems().length > 0}>
          <Select
            items={secondaryOverflowItems()}
            value={null}
            searchable={secondaryOverflowItems().length > 6}
            searchPlaceholder={shellT().secondarySubtitle}
            placement="bottom"
            align="start"
            offset={4}
            onChange={(e) => {
              if (e.value) props.onSelectSecondaryTrack(e.value);
            }}
            accessibilityLabel={shellT().moreSubtitles(secondaryOverflowItems().length)}
            popupClass="w-[240px] rounded-xl border border-line bg-popover p-1 shadow-2xl"
            listClass="max-h-[240px]"
            searchClass="mb-1 h-7 rounded-md border border-line bg-well px-2 text-xs text-foreground placeholder:text-dim"
            itemClass="rounded-md px-2.5 py-1.5 text-xs text-foreground focus:bg-well selected:bg-brand-soft selected:font-semibold selected:text-brand"
            trigger={
              <View class="shrink-0 flex-row items-center justify-center rounded-md border border-dashed border-line bg-well/60 px-2.5 py-1 transition hover:bg-well active:bg-accent">
                <Text class="font-mono text-xs font-medium text-muted-foreground">
                  ...
                </Text>
              </View>
            }
          />
        </If>

        <If when={Boolean(secondaryHint())}>
          <Text class="ml-1 text-[11px] text-dim">{secondaryHint()}</Text>
        </If>
      </View>
    </View>
  );
}
