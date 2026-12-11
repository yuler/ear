import { platform, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import { AppTooltip } from "../ui/AppTooltip";
import { Icon } from "../ui/Icon";
import { t, type EarLocale } from "../ui/i18n";
import { macTitleBarInsets } from "../ui/titleBarInsets";
import {
  GLASS_CAPSULE_CLASS,
  GLASS_CIRCLE_CLASS,
  GLASS_INTERACTIVE_STYLE,
  GLASS_REGULAR_STYLE,
} from "./playerGlass";
import { PLAYER_HEADER_H, type PlayerLayoutMode } from "./playerLayout";

export type VideoDetailHeaderProps = {
  title: () => string;
  onBack: () => void;
  language: () => EarLocale;
  /** While playing (paused === false), the header fades out unless hovered/focused. */
  paused?: () => boolean;
  /** Syncs visibility with stage hover/pause state when provided. */
  visible?: () => boolean;
  /** Overlays directly on the dark video stage (true by default). */
  overVideo?: () => boolean;
  /** Optional width constraint so the header spans only the video stage in side mode. */
  width?: () => number;
  /** Layout toggle & subtitles panel toggle in top-right Liquid Glass capsule. */
  layoutMode?: () => PlayerLayoutMode;
  layoutManual?: () => boolean;
  onToggleLayout?: () => void;
  showSubtitles?: () => boolean;
  onToggleSubtitles?: () => void;
  onControlsMouseEnter?: () => void;
  onControlsMouseLeave?: () => void;
};

/** Pure visibility rule: shown when paused, hovered, or keyboard-focused. */
export function shouldShowPlayerHeader(
  paused: boolean,
  hovered: boolean,
  focused = false,
): boolean {
  return paused || hovered || focused;
}

/**
 * Floating slim player header aligned with iOS `VideoStageTopBar`:
 * left Liquid Glass circular Back button, title, and right Liquid Glass capsule
 * for layout & subtitles panel toggles.
 */
export function VideoDetailHeader(props: VideoDetailHeaderProps) {
  const m = () => t(props.language());
  const leftInset = () => macTitleBarInsets().left;
  const hovered = signal(false);
  const paused = () => props.paused?.() ?? true;
  const overVideo = () => props.overVideo?.() ?? true;
  const visible = () =>
    props.visible
      ? props.visible() || hovered()
      : shouldShowPlayerHeader(paused(), hovered());

  const showLayoutToggle = () =>
    Boolean(
      props.onToggleLayout &&
        props.layoutMode &&
        props.showSubtitles?.() !== false,
    );
  const showSubtitlesToggle = () => Boolean(props.onToggleSubtitles);
  const hasTrailingCapsule = () => showLayoutToggle() || showSubtitlesToggle();
  const isMac = platform.os === "macos";

  return (
    <>
      {/* Always-active macOS titlebar drag strip: works even when the floating header fades out while playing. */}
      <If when={isMac}>
        <View
          desktop={{ windowDrag: true }}
          onMouseEnter={() => {
            hovered.set(true);
            props.onControlsMouseEnter?.();
          }}
          onMouseLeave={() => {
            hovered.set(false);
            props.onControlsMouseLeave?.();
          }}
          style={{
            height: PLAYER_HEADER_H,
            ...(props.width ? { width: props.width() } : {}),
          }}
          class={`absolute top-0 left-0 z-30 ${props.width ? "" : "right-0"}`}
        />
      </If>

      <View
        onMouseEnter={() => {
          hovered.set(true);
          props.onControlsMouseEnter?.();
        }}
        onMouseLeave={() => {
          hovered.set(false);
          props.onControlsMouseLeave?.();
        }}
        style={{
          height: PLAYER_HEADER_H + 18,
          ...(props.width ? { width: props.width() } : {}),
          opacity: visible() ? 1 : 0,
          pointerEvents: visible() ? "box-none" : "none",
          transitionProperty: "opacity",
          transitionDuration: "240ms",
          transitionTimingFunction: "ease-out",
        }}
        focusWithinStyle={{ opacity: 1 }}
        class={`absolute top-0 left-0 z-30 flex-col justify-start ${
          props.width ? "" : "right-0"
        } ${
          overVideo()
            ? "bg-linear-to-b from-black/75 via-black/35 to-transparent"
            : "bg-linear-to-b from-background/95 via-background/65 to-transparent"
        }`}
      >
        <View
          desktop={{ windowDrag: isMac }}
          style={{
            height: PLAYER_HEADER_H + 4,
            paddingLeft: leftInset() > 0 ? leftInset() + 10 : 12,
            pointerEvents: visible() ? "auto" : "none",
          }}
          class="relative w-full flex-row items-center gap-2.5 pr-3 pt-1"
        >
        <Button
          onPress={props.onBack}
          style={GLASS_INTERACTIVE_STYLE}
          class={`${GLASS_CIRCLE_CLASS} z-10 h-8 w-8 shrink-0`}
          accessibilityLabel={m().backToLibrary}
          tooltip={<AppTooltip label={`${m().backToLibrary} (Esc)`} />}
        >
          <Icon name="chevron-left" size={16} color="#ffffff" />
        </Button>

        <View class="pointer-events-none min-w-0 flex-1 justify-center">
          <Text
            class={`truncate text-xs font-medium ${
              overVideo() ? "text-white/90" : "text-foreground"
            }`}
            accessibilityLabel={props.title()}
          >
            {props.title()}
          </Text>
        </View>

        <If when={hasTrailingCapsule()}>
          <View
            style={GLASS_REGULAR_STYLE}
            class={`${GLASS_CAPSULE_CLASS} z-10 h-8 shrink-0 overflow-hidden px-0.5`}
          >
            <If when={showLayoutToggle()}>
              <Button
                onPress={() => props.onToggleLayout?.()}
                class="h-7 w-8 items-center justify-center rounded-full transition hover:bg-white/15 active:scale-95"
                accessibilityLabel={
                  props.layoutMode?.() === "side"
                    ? m().switchToStackedLayout
                    : m().switchToSideLayout
                }
                tooltip={
                  <AppTooltip
                    label={
                      props.layoutMode?.() === "side"
                        ? m().switchToStackedLayout
                        : m().switchToSideLayout
                    }
                  />
                }
              >
                <Icon
                  name={
                    props.layoutMode?.() === "side"
                      ? "layout-stacked"
                      : "layout-side"
                  }
                  size={14}
                  tone={props.layoutManual?.() ? "brand" : undefined}
                  color={
                    props.layoutManual?.()
                      ? undefined
                      : "rgba(255, 255, 255, 0.92)"
                  }
                />
              </Button>
            </If>

            <If when={showLayoutToggle() && showSubtitlesToggle()}>
              <View class="h-3.5 w-px bg-white/20" />
            </If>

            <If when={showSubtitlesToggle()}>
              <Button
                onPress={() => props.onToggleSubtitles?.()}
                class="h-7 w-8 items-center justify-center rounded-full transition hover:bg-white/15 active:scale-95"
                accessibilityLabel={
                  props.showSubtitles?.() !== false
                    ? m().hideSubtitlesPanel
                    : m().showSubtitlesPanel
                }
                tooltip={
                  <AppTooltip
                    label={
                      props.showSubtitles?.() !== false
                        ? m().hideSubtitlesPanel
                        : m().showSubtitlesPanel
                    }
                  />
                }
              >
                <Icon
                  name="subtitles"
                  size={14}
                  tone={props.showSubtitles?.() !== false ? "brand" : undefined}
                  color={
                    props.showSubtitles?.() !== false
                      ? undefined
                      : "rgba(255, 255, 255, 0.92)"
                  }
                />
              </Button>
            </If>
          </View>
        </If>
        </View>
      </View>
    </>
  );
}
