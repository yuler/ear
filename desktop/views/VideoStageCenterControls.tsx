import { Text, View } from "nsh";
import { Button } from "nsh/base";
import { AppTooltip } from "../ui/AppTooltip";
import { Icon } from "../ui/Icon";
import { t, type EarLocale } from "../ui/i18n";
import {
  GLASS_CIRCLE_CLASS,
  GLASS_INTERACTIVE_STYLE,
  GLASS_REGULAR_STYLE,
} from "./playerGlass";

export type SeekBurstState = {
  isForward: boolean;
  totalSeconds: number;
  pulseId: number;
};

/**
 * Symmetric 3-button Liquid Glass center transport controls aligned with iOS:
 * Prev Sentence (skip-back) · Play/Pause (dead center) · Next Sentence (skip-forward).
 */
export function VideoStageCenterControls(props: {
  paused: () => boolean;
  hasSentences: () => boolean;
  visible: () => boolean;
  language: () => EarLocale;
  onPrevSentence: () => void;
  onTogglePlay: () => void;
  onNextSentence: () => void;
  onControlsMouseEnter?: () => void;
  onControlsMouseLeave?: () => void;
}) {
  const m = () => t(props.language());

  return (
    <View
      style={{
        opacity: props.visible() ? 1 : 0,
        pointerEvents: props.visible() ? "auto" : "none",
        transitionProperty: "opacity",
        transitionDuration: "200ms",
        transitionTimingFunction: "ease-out",
      }}
      class="pointer-events-none absolute inset-0 z-20 items-center justify-center"
    >
      <View
        onMouseEnter={() => props.onControlsMouseEnter?.()}
        onMouseLeave={() => props.onControlsMouseLeave?.()}
        onPressDown={(e: any) => {
          e?.stopPropagation?.();
        }}
        class="pointer-events-auto flex-row items-center gap-6"
      >
        <If when={props.hasSentences()}>
          <Button
            onPress={props.onPrevSentence}
            style={GLASS_INTERACTIVE_STYLE}
            class={`${GLASS_CIRCLE_CLASS} h-10 w-10`}
            accessibilityLabel={m().previousSentenceFull}
            tooltip={<AppTooltip label={`${m().previousSentenceFull} (←)`} />}
          >
            <Icon name="skip-back" size={16} color="rgba(255, 255, 255, 0.95)" />
          </Button>
        </If>

        <Button
          onPress={props.onTogglePlay}
          style={GLASS_INTERACTIVE_STYLE}
          class={`${GLASS_CIRCLE_CLASS} h-14 w-14`}
          accessibilityLabel={props.paused() ? m().play : m().pause}
          tooltip={
            <AppTooltip
              label={`${props.paused() ? m().play : m().pause} (Space)`}
            />
          }
        >
          <View style={props.paused() ? { transform: "translateX(1.5px)" } : undefined}>
            <Icon
              name={props.paused() ? "play" : "pause"}
              size={22}
              color="#ffffff"
            />
          </View>
        </Button>

        <If when={props.hasSentences()}>
          <Button
            onPress={props.onNextSentence}
            style={GLASS_INTERACTIVE_STYLE}
            class={`${GLASS_CIRCLE_CLASS} h-10 w-10`}
            accessibilityLabel={m().nextSentenceFull}
            tooltip={<AppTooltip label={`${m().nextSentenceFull} (→)`} />}
          >
            <Icon name="skip-forward" size={16} color="rgba(255, 255, 255, 0.95)" />
          </Button>
        </If>
      </View>
    </View>
  );
}

/**
 * Floating Liquid Glass seek burst indicator shown on double-click left/right
 * or keyboard ±10s seek, aligned with iOS `SeekBurstFeedback`.
 */
export function SeekBurstHud(props: { burst: () => SeekBurstState | null }) {
  return (
    <If when={props.burst()}>
      {(getBurst) => {
        const isForward = () => getBurst().isForward;
        return (
          <View
            class={`pointer-events-none absolute inset-y-0 z-25 items-center justify-center ${
              isForward() ? "right-0 w-1/3" : "left-0 w-1/3"
            }`}
          >
            <View
              style={GLASS_REGULAR_STYLE}
              class="flex-row items-center gap-1.5 rounded-full border border-white/25 bg-black/50 px-3.5 py-2 shadow-xl backdrop-blur-md"
            >
              <If when={!isForward()}>
                <Icon name="skip-back" size={14} color="#ffffff" />
              </If>
              <Text class="font-mono text-xs font-semibold tabular-nums text-white">
                {isForward()
                  ? `+${getBurst().totalSeconds}s`
                  : `-${getBurst().totalSeconds}s`}
              </Text>
              <If when={isForward()}>
                <Icon name="skip-forward" size={14} color="#ffffff" />
              </If>
            </View>
          </View>
        );
      }}
    </If>
  );
}
