import { Text, View } from "nsh";
import { Button } from "nsh/base";
import type { PlaybackRate } from "../player";
import { AppTooltip } from "../ui/AppTooltip";
import { Icon, type IconName } from "../ui/Icon";
import { t, type EarLocale } from "../ui/i18n";
import type { Sentence } from "../youtube/types";
import {
  GLASS_INTERACTIVE_STYLE,
  GLASS_PILL_CLASS,
  glassControlTextClass,
} from "./playerGlass";
import { formatSentenceTime } from "./sentencePlayer";
import { sampleSeekBarTicks } from "./sentenceWindow";

export type VideoPlayerControlsProps = {
  paused: () => boolean;
  currentTimeSec: () => number;
  durationSec: () => number;
  onSeek: (seconds: number) => void;
  sentences: () => Sentence[];
  onRepeatSentence: () => void;
  rate: () => PlaybackRate;
  onCycleRate: () => void;
  muted?: () => boolean;
  onToggleMute?: () => void;
  sentencePause: () => boolean;
  onToggleSentencePause: () => void;
  maskAll: () => boolean;
  onToggleMask: () => void;
  /** Shown when the video has secondary (bilingual) captions. */
  showBilingual?: () => boolean;
  hasSecondaryCaptions?: () => boolean;
  onToggleBilingual?: () => void;
  /** Omitted for audio-only entries (nothing to block). */
  blockerEnabled?: () => boolean;
  onToggleBlocker?: () => void;
  /** Shown only for locally downloaded `.mp4` videos. */
  canCast?: () => boolean;
  casting?: () => boolean;
  onOpenCast?: () => void;
  language: () => EarLocale;
  /** When false (playing & idle), full overlay fades out leaving only the slim blue progress line. */
  visible?: () => boolean;
  /** Hide optional text labels when the video box is narrow. */
  compact?: () => boolean;
  /** Video stage width in points for progressive single-line control density. */
  videoWidth?: () => number;
  onControlsMouseEnter?: () => void;
  onControlsMouseLeave?: () => void;
};

/** Pure visibility rule: shown when paused, actively hovered, or keyboard-focused. */
export function shouldShowPlayerControls(
  paused: boolean,
  hovered: boolean,
  focused = false,
): boolean {
  return paused || hovered || focused;
}

export type PlayerControlsDensity = {
  /** Collapse text labels on toggle buttons into icon-only + hover tooltip. */
  iconOnlyToggles: boolean;
  /** Show only elapsed time (omit "/ total") on ultra-narrow stages (e.g. 800x560 portrait). */
  compactTime: boolean;
};

/** Progressive single-line density so bottom controls stay on one crisp row across all widths. */
export function resolveControlsDensity(
  videoWidth: number,
  forceCompact = false,
): PlayerControlsDensity {
  return {
    iconOnlyToggles: forceCompact || videoWidth < 860,
    compactTime: videoWidth > 0 && videoWidth < 480,
  };
}

function GlassIconButton(props: {
  icon: IconName;
  label: string;
  onPress: () => void;
  active?: boolean;
}) {
  const active = () => Boolean(props.active);
  return (
    <Button
      onPress={props.onPress}
      style={GLASS_INTERACTIVE_STYLE}
      class={`${GLASS_PILL_CLASS} w-7 px-0`}
      accessibilityLabel={props.label}
      tooltip={<AppTooltip label={props.label} />}
    >
      <Icon
        name={props.icon}
        size={14}
        tone={active() ? "brand" : undefined}
        color={active() ? undefined : "rgba(255, 255, 255, 0.92)"}
      />
    </Button>
  );
}

/** YouTube-style full-width blue seekable progress track with sentence ticks. */
function SeekBar(props: {
  currentTimeSec: () => number;
  durationSec: () => number;
  onSeek: (seconds: number) => void;
  sentences: () => Sentence[];
  language: () => EarLocale;
}) {
  let trackWidth = 0;
  const dur = () => Math.max(0.1, props.durationSec());
  const percent = () =>
    Math.min(
      100,
      Math.max(0, (Math.max(0, props.currentTimeSec()) / dur()) * 100),
    );
  const ticks = () => sampleSeekBarTicks(props.sentences(), dur());

  return (
    <View
      onLayout={(e) => {
        trackWidth = e.bounds.size.width;
      }}
      onPress={(e: { position?: { x: number } }) => {
        const x = e?.position?.x;
        if (typeof x === "number" && trackWidth > 0) {
          props.onSeek(Math.max(0, Math.min(1, x / trackWidth)) * dur());
        }
      }}
      class="group relative h-4 w-full cursor-pointer justify-center"
      accessibilityLabel={t(props.language()).seekProgress}
    >
      <View class="relative h-[3px] w-full overflow-hidden rounded-full bg-white/25 transition-all group-hover:h-[5px]">
        <View style={{ width: `${percent()}%` }} class="h-full bg-brand" />
        <Each of={ticks()} key={(pct, idx) => `${idx}-${Math.round(pct * 10)}`}>
          {(pct) => (
            <View
              style={{ left: `${pct()}%` }}
              class="pointer-events-none absolute inset-y-0 w-px bg-black/50"
            />
          )}
        </Each>
      </View>
      <View
        style={{ left: `${percent()}%` }}
        class="pointer-events-none absolute -ml-1.5 h-3 w-3 rounded-full border border-white/90 bg-brand shadow-md transition-transform group-hover:scale-125"
      />
    </View>
  );
}

/**
 * Liquid Glass bottom control bar aligned with iOS `VideoStageBottomBar`:
 * seek bar above a single row with Repeat/Mute/Time on the left and
 * Rate/SentencePause/Mask/Blocker on the right. Primary transport (Prev/Play/Next)
 * lives in the centered Liquid Glass cluster.
 */
export function VideoPlayerControls(props: VideoPlayerControlsProps) {
  const m = () => t(props.language());
  const visible = () => props.visible?.() ?? true;
  const density = () =>
    resolveControlsDensity(
      props.videoWidth?.() ?? (props.compact?.() ? 560 : 1000),
      Boolean(props.compact?.()),
    );
  const dur = () => Math.max(0.1, props.durationSec());
  const percent = () =>
    Math.min(
      100,
      Math.max(0, (Math.max(0, props.currentTimeSec()) / dur()) * 100),
    );

  return (
    <>
      {/* Persistent slim blue progress line at the very bottom when controls auto-hide */}
      <View
        style={{
          opacity: visible() ? 0 : 1,
          transitionProperty: "opacity",
          transitionDuration: "220ms",
          transitionTimingFunction: "ease-out",
        }}
        class="pointer-events-none absolute right-0 bottom-0 left-0 z-20 h-[3px] bg-white/20"
      >
        <View style={{ width: `${percent()}%` }} class="h-full bg-brand" />
      </View>

      {/* Full bottom gradient overlay */}
      <View
        onMouseEnter={() => props.onControlsMouseEnter?.()}
        onMouseLeave={() => props.onControlsMouseLeave?.()}
        onPressDown={(e: any) => {
          e?.stopPropagation?.();
        }}
        style={{
          opacity: visible() ? 1 : 0,
          pointerEvents: visible() ? "auto" : "none",
          transitionProperty: "opacity",
          transitionDuration: "220ms",
          transitionTimingFunction: "ease-out",
        }}
        focusWithinStyle={{ opacity: 1 }}
        class="absolute right-0 bottom-0 left-0 z-20 flex-col justify-end bg-linear-to-t from-black/85 via-black/48 to-transparent px-3 pt-7 pb-2.5"
      >
        <SeekBar
          currentTimeSec={props.currentTimeSec}
          durationSec={props.durationSec}
          onSeek={props.onSeek}
          sentences={props.sentences}
          language={props.language}
        />

        <View class="mt-1 flex-row items-center justify-between gap-2">
          <View class="shrink-0 flex-row items-center gap-1.5">
            <GlassIconButton
              icon="repeat"
              label={`${m().repeatSentenceFull} (R)`}
              onPress={props.onRepeatSentence}
            />
            <If when={Boolean(props.onToggleMute)}>
              <GlassIconButton
                icon={props.muted?.() ? "volume-x" : "volume"}
                label={props.muted?.() ? m().unmute : m().mute}
                onPress={() => props.onToggleMute?.()}
                active={Boolean(props.muted?.())}
              />
            </If>
            <View class="ml-0.5 flex-row items-center gap-1 select-none">
              <Text class="font-mono text-[11px] font-medium tabular-nums text-white/95">
                {formatSentenceTime(Math.max(0, props.currentTimeSec()) * 1000)}
              </Text>
              <If when={!density().compactTime}>
                <Text class="font-mono text-[11px] text-white/45">/</Text>
                <Text class="font-mono text-[11px] tabular-nums text-white/70">
                  {formatSentenceTime(dur() * 1000)}
                </Text>
              </If>
            </View>
          </View>

          <View class="shrink-0 flex-row items-center gap-1.5">
            <Button
              onPress={() => {
                if (!props.casting?.()) props.onCycleRate();
              }}
              disabled={Boolean(props.casting?.())}
              style={GLASS_INTERACTIVE_STYLE}
              class={`${GLASS_PILL_CLASS} min-w-10 ${props.casting?.() ? "opacity-40" : ""}`}
              accessibilityLabel={m().playbackSpeed}
              tooltip={
                <AppTooltip
                  label={
                    props.casting?.()
                      ? m().castUnsupportedDlna
                      : `${m().playbackSpeed} ([ / ])`
                  }
                />
              }
            >
              <Text
                class={`font-mono text-xs font-semibold tabular-nums ${glassControlTextClass(
                  !props.casting?.() && props.rate() !== 1,
                  "text-white/90",
                )}`}
              >
                {props.casting?.() ? "1x" : `${props.rate()}x`}
              </Text>
            </Button>

            <Button
              onPress={() => {
                if (!props.casting?.()) props.onToggleSentencePause();
              }}
              disabled={Boolean(props.casting?.())}
              style={GLASS_INTERACTIVE_STYLE}
              class={`${GLASS_PILL_CLASS} ${props.casting?.() ? "opacity-40" : ""}`}
              accessibilityLabel={m().sentencePauseToggle}
              tooltip={
                <AppTooltip
                  label={
                    props.casting?.()
                      ? m().castUnsupportedDlna
                      : props.sentencePause()
                        ? m().sentencePauseOn
                        : m().sentencePauseOff
                  }
                />
              }
              selected={!props.casting?.() && props.sentencePause()}
            >
              <Icon
                name="sentence-pause"
                size={14}
                tone={!props.casting?.() && props.sentencePause() ? "brand" : undefined}
                color={
                  !props.casting?.() && props.sentencePause()
                    ? undefined
                    : "rgba(255, 255, 255, 0.92)"
                }
              />
              <If when={!density().iconOnlyToggles}>
                <Text
                  class={`text-xs font-medium ${glassControlTextClass(
                    !props.casting?.() && props.sentencePause(),
                  )}`}
                >
                  {m().sentencePause}
                </Text>
              </If>
            </Button>

            <If when={Boolean(props.hasSecondaryCaptions?.() && props.onToggleBilingual)}>
              <Button
                onPress={() => props.onToggleBilingual?.()}
                style={GLASS_INTERACTIVE_STYLE}
                class={GLASS_PILL_CLASS}
                accessibilityLabel={m().toggleBilingualSubtitles}
                tooltip={<AppTooltip label={m().toggleBilingualSubtitles} />}
              >
                <Text
                  class={`text-xs font-semibold ${glassControlTextClass(
                    props.showBilingual?.() !== false,
                  )}`}
                >
                  {props.showBilingual?.() !== false
                    ? m().bilingualMode
                    : m().primaryOnlyMode}
                </Text>
              </Button>
            </If>

            <Button
              onPress={props.onToggleMask}
              style={GLASS_INTERACTIVE_STYLE}
              class={GLASS_PILL_CLASS}
              accessibilityLabel={m().toggleSubtitlesMask}
              tooltip={
                <AppTooltip
                  label={`${
                    props.maskAll() ? m().maskedCaptions : m().showCaptions
                  } (M)`}
                />
              }
            >
              <Icon
                name={props.maskAll() ? "eye-off" : "eye"}
                size={14}
                tone={props.maskAll() ? "brand" : undefined}
                color={props.maskAll() ? undefined : "rgba(255, 255, 255, 0.92)"}
              />
              <If when={!density().iconOnlyToggles}>
                <Text
                  class={`text-xs font-medium ${glassControlTextClass(
                    props.maskAll(),
                  )}`}
                >
                  {props.maskAll() ? m().masked : m().captions}
                </Text>
              </If>
            </Button>

            <If when={Boolean(props.onToggleBlocker) && !props.casting?.()}>
              <Button
                onPress={() => props.onToggleBlocker?.()}
                style={GLASS_INTERACTIVE_STYLE}
                class={GLASS_PILL_CLASS}
                accessibilityLabel={m().toggleSubtitleBlocker}
                tooltip={<AppTooltip label={m().toggleSubtitleBlocker} />}
              >
                <Icon
                  name="subtitle-block"
                  size={14}
                  tone={props.blockerEnabled?.() ? "brand" : undefined}
                  color={
                    props.blockerEnabled?.()
                      ? undefined
                      : "rgba(255, 255, 255, 0.92)"
                  }
                />
                <If when={!density().iconOnlyToggles}>
                  <Text
                    class={`text-xs font-medium ${glassControlTextClass(
                      Boolean(props.blockerEnabled?.()),
                    )}`}
                  >
                    {m().subtitleBlocker}
                  </Text>
                </If>
              </Button>
            </If>

            <If when={Boolean(props.canCast?.() && props.onOpenCast)}>
              <GlassIconButton
                icon="cast"
                label={m().castToTv}
                onPress={() => props.onOpenCast?.()}
                active={Boolean(props.casting?.())}
              />
            </If>
          </View>
        </View>
      </View>
    </>
  );
}
