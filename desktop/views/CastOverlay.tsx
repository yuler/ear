import { Image, signal, Text, View } from "nsh";
import { Button, Input } from "nsh/base";
import {
  addManualCastDevice,
  castConnecting,
  castDevices,
  castDiscovering,
  castError,
  castPause,
  castPlay,
  castSetMute,
  castSetVolume,
  castState,
  discoverCastDevices,
  getRememberedCastDevice,
  mergeCastDeviceList,
  type CastDevice,
} from "../cast/service";
import { Icon } from "../ui/Icon";
import { t, type EarLocale } from "../ui/i18n";

export function CastStageCard(props: {
  posterUrl: () => string;
  language: () => EarLocale;
  onOpenPicker: () => void;
  onDisconnect: () => void;
}) {
  const m = () => t(props.language());
  const st = () => castState();
  const deviceName = () => st().device?.name ?? "TV";
  const statusLabel = () => {
    if (castConnecting() || st().transportState === "TRANSITIONING") {
      return m().castConnecting;
    }
    return st().transportState === "PAUSED" ? m().castPaused : m().castPlaying;
  };
  let volTrackWidth = 0;

  return (
    <View class="absolute inset-0 z-10 flex-col items-center justify-center overflow-hidden bg-black">
      <Image
        src={props.posterUrl()}
        class="pointer-events-none absolute inset-0 h-full w-full scale-110 object-cover opacity-30"
      />
      <View class="pointer-events-none absolute inset-0 bg-black/60" />

      <View class="relative z-10 w-[340px] max-w-[88%] flex-col items-center gap-3 rounded-2xl border border-white/15 bg-black/55 px-6 py-5 shadow-2xl">
        <View class="h-11 w-11 items-center justify-center rounded-full bg-brand/20">
          <Icon name="cast" size={22} tone="brand" />
        </View>

        <View class="flex-col items-center gap-1">
          <Text class="text-center text-sm font-semibold text-white">
            {m().castingTo(deviceName())}
          </Text>
          <Text class="text-xs text-white/65">{statusLabel()}</Text>
        </View>

        <If when={Boolean(st().device?.renderingControlUrl)}>
          <View class="mt-1 w-full flex-row items-center gap-2.5">
            <Button
              onPress={() => castSetMute(!st().muted)}
              class="h-7 w-7 items-center justify-center rounded-full bg-white/10 hover:bg-white/20"
              accessibilityLabel={st().muted ? m().unmute : m().mute}
            >
              <Icon
                name={st().muted ? "volume-x" : "volume"}
                size={14}
                color="rgba(255,255,255,0.9)"
              />
            </Button>
            <View
              onLayout={(e) => {
                volTrackWidth = e.bounds.size.width;
              }}
              onPress={(e: { position?: { x: number } }) => {
                const x = e?.position?.x;
                if (typeof x === "number" && volTrackWidth > 0) {
                  const pct = Math.max(0, Math.min(1, x / volTrackWidth));
                  castSetVolume(Math.round(pct * 100));
                }
              }}
              class="relative h-5 flex-1 cursor-pointer justify-center"
              accessibilityLabel={m().castVolume}
            >
              <View class="h-1.5 w-full overflow-hidden rounded-full bg-white/20">
                <View
                  style={{ width: `${st().muted ? 0 : st().volume}%` }}
                  class="h-full bg-brand"
                />
              </View>
            </View>
            <Text class="w-8 text-right font-mono text-[11px] tabular-nums text-white/75">
              {st().muted ? 0 : st().volume}%
            </Text>
          </View>
        </If>

        <View class="mt-1 flex-row items-center gap-2">
          <Button
            onPress={() =>
              st().transportState === "PLAYING" ? castPause() : castPlay()
            }
            class="h-8 w-8 items-center justify-center rounded-full bg-brand hover:bg-brand/90"
            accessibilityLabel={
              st().transportState === "PLAYING" ? m().pause : m().play
            }
          >
            <Icon
              name={st().transportState === "PLAYING" ? "pause" : "play"}
              size={14}
              color="white"
            />
          </Button>
          <Button
            onPress={props.onOpenPicker}
            class="h-8 rounded-full border border-white/15 bg-white/10 px-3.5 hover:bg-white/20"
          >
            <Text class="text-xs font-medium text-white/90">
              {m().castSwitchDevice}
            </Text>
          </Button>
          <Button
            onPress={props.onDisconnect}
            class="h-8 rounded-full bg-red-500/85 px-3.5 hover:bg-red-500"
          >
            <Text class="text-xs font-semibold text-white">
              {m().castDisconnect}
            </Text>
          </Button>
        </View>
      </View>
    </View>
  );
}

export function CastDevicePopover(props: {
  open: () => boolean;
  language: () => EarLocale;
  onSelectDevice: (device: CastDevice) => void;
  onDisconnect: () => void;
  onClose: () => void;
}) {
  const m = () => t(props.language());
  const manualOpen = signal(false);
  const manualUrl = signal("");

  const remembered = () => getRememberedCastDevice();
  const list = () => mergeCastDeviceList(castDevices(), remembered());
  const activeId = () => (castState().connected ? castState().device?.id : null);

  const submitManual = () => {
    const raw = manualUrl().trim();
    if (!raw) return;
    addManualCastDevice(raw, (dev) => {
      manualUrl.set("");
      manualOpen.set(false);
      props.onSelectDevice(dev);
    });
  };

  return (
    <If when={props.open()}>
      <View
        onPress={props.onClose}
        class="fixed inset-0 z-50 items-center justify-center bg-black/50 p-4"
      >
        <View
          onPress={(e: any) => e?.stopPropagation?.()}
          class="w-[380px] max-w-full flex-col gap-3 rounded-2xl border border-border bg-background p-4 shadow-2xl"
        >
          <View class="flex-row items-center justify-between">
            <View class="flex-row items-center gap-2">
              <Icon name="cast" size={16} tone="brand" />
              <Text class="text-sm font-semibold text-foreground">
                {m().castDevicesTitle}
              </Text>
            </View>
            <View class="flex-row items-center gap-1.5">
              <Button
                onPress={() => discoverCastDevices()}
                disabled={castDiscovering()}
                class="h-7 rounded-md border border-border bg-well px-2.5 hover:bg-muted"
              >
                <Text class="text-xs text-foreground">
                  {castDiscovering() ? m().castScanning : m().castRescan}
                </Text>
              </Button>
              <Button
                onPress={props.onClose}
                class="h-7 w-7 items-center justify-center rounded-md hover:bg-muted"
                accessibilityLabel={m().back}
              >
                <Icon name="x" size={14} tone="muted-foreground" />
              </Button>
            </View>
          </View>

          <If when={Boolean(castError())}>
            <View class="rounded-lg border border-red-500/30 bg-red-500/10 px-3 py-2">
              <Text class="text-xs text-red-400">{castError()}</Text>
            </View>
          </If>

          <View class="flex-col gap-1.5">
            <If when={list().length === 0 && !castDiscovering()}>
              <View class="items-center rounded-xl border border-dashed border-border py-5">
                <Text class="text-xs text-muted-foreground">
                  {m().castNoDevices}
                </Text>
              </View>
            </If>

            <Each of={list()} key={(d) => d.id}>
              {(dev) => {
                const isActive = () => activeId() === dev().id;
                const isLast = () => remembered()?.id === dev().id;
                return (
                  <Button
                    onPress={() => props.onSelectDevice(dev())}
                    class={`w-full flex-row items-center justify-between rounded-xl border px-3 py-2.5 ${
                      isActive()
                        ? "border-brand/60 bg-brand/10"
                        : "border-border bg-well/60 hover:bg-muted"
                    }`}
                  >
                    <View class="min-w-0 flex-1 flex-col items-start gap-0.5">
                      <View class="flex-row items-center gap-1.5">
                        <Text class="truncate text-sm font-medium text-foreground">
                          {dev().name}
                        </Text>
                        <If when={isLast() && !isActive()}>
                          <Text class="rounded bg-muted px-1.5 py-0.5 text-[10px] text-muted-foreground">
                            {m().castLastUsed}
                          </Text>
                        </If>
                      </View>
                      <Text class="font-mono text-[11px] text-muted-foreground">
                        {dev().host}
                      </Text>
                    </View>
                    <If when={isActive()}>
                      <Icon name="check" size={15} tone="brand" />
                    </If>
                  </Button>
                );
              }}
            </Each>
          </View>

          <If when={castState().connected}>
            <Button
              onPress={() => {
                props.onDisconnect();
                props.onClose();
              }}
              class="h-8 w-full items-center justify-center rounded-lg border border-red-500/30 bg-red-500/10 hover:bg-red-500/20"
            >
              <Text class="text-xs font-medium text-red-400">
                {m().castDisconnect}
              </Text>
            </Button>
          </If>

          <View class="border-t border-border pt-2">
            <Button
              onPress={() => manualOpen.set(!manualOpen())}
              class="w-full flex-row items-center justify-between py-1"
            >
              <Text class="text-xs text-muted-foreground">
                {m().castManualToggle}
              </Text>
              <Icon
                name={manualOpen() ? "chevron-left" : "chevron-right"}
                size={12}
                tone="muted-foreground"
              />
            </Button>
            <If when={manualOpen()}>
              <View class="mt-2 flex-row items-center gap-2">
                <Input
                  value={manualUrl()}
                  onChange={(e) => manualUrl.set(e.value)}
                  onSubmit={submitManual}
                  placeholder={m().castManualPlaceholder}
                  autoCapitalize="none"
                  autoCorrect={false}
                  class="h-8 flex-1 rounded-lg border border-border bg-well px-2.5 text-xs text-foreground"
                />
                <Button
                  onPress={submitManual}
                  class="h-8 rounded-lg bg-brand px-3"
                >
                  <Text class="text-xs font-semibold text-white">
                    {m().castManualAdd}
                  </Text>
                </Button>
              </View>
            </If>
          </View>
        </View>
      </View>
    </If>
  );
}
