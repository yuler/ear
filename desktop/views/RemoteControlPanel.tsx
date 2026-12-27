import { signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import {
  remotePeerPlaybackStates,
  remotePlaybackStates,
  type RemotePlaybackState,
} from "../mirror/remote";
import {
  mirrorSnapshot,
  sendRemoteCommand,
  type MirrorServerSnapshot,
  type NowPlayingPresence,
} from "../mirror/service";
import { Icon } from "../ui/Icon";
import { shellT } from "../ui/shellI18n";
import { showToast } from "../ui/Toast";
import { formatPlaybackTimestamp, remoteActiveSessions } from "./HandoffBanner";

const REMOTE_RATES = [0.75, 1, 1.25, 1.5] as const;

export interface RemoteControlTarget {
  deviceId: string;
  deviceName: string;
  videoId?: string | null;
  title?: string | null;
  isPlaying: boolean;
  positionSec: number;
  durationSec?: number | null;
  rate: number;
  sentenceIndex?: number | null;
  totalSentences?: number | null;
  abLoopActive: boolean;
  updatedAt: number;
}

/** Merge live `remotePlaybackStates` with fallback `activeSessions` (excluding this hub). */
export function resolveRemoteTargets(
  states: RemotePlaybackState[],
  snapshot: MirrorServerSnapshot | null,
): RemoteControlTarget[] {
  const localId = snapshot?.serverId ?? null;
  const byId = new Map<string, RemoteControlTarget>();

  for (const s of remotePeerPlaybackStates(states, localId)) {
    byId.set(s.deviceId, {
      deviceId: s.deviceId,
      deviceName: s.deviceName,
      videoId: s.videoId ?? null,
      title: s.title ?? null,
      isPlaying: s.isPlaying,
      positionSec: s.positionSec,
      durationSec: s.durationSec ?? null,
      rate: s.rate > 0 ? s.rate : 1,
      sentenceIndex: s.sentenceIndex ?? null,
      totalSentences: s.totalSentences ?? null,
      abLoopActive: s.abLoopActive,
      updatedAt: s.updatedAt,
    });
  }

  for (const s of remoteActiveSessions(snapshot)) {
    if (byId.has(s.deviceId)) continue;
    byId.set(s.deviceId, fromPresence(s));
  }

  return Array.from(byId.values()).sort((a, b) => {
    if (a.isPlaying !== b.isPlaying) return a.isPlaying ? -1 : 1;
    return b.updatedAt - a.updatedAt;
  });
}

function fromPresence(s: NowPlayingPresence): RemoteControlTarget {
  return {
    deviceId: s.deviceId,
    deviceName: s.deviceName,
    videoId: s.videoId,
    title: s.title,
    isPlaying: s.isPlaying,
    positionSec: s.positionSec,
    durationSec: s.durationSec ?? null,
    rate: 1,
    sentenceIndex: null,
    totalSentences: null,
    abLoopActive: false,
    updatedAt: s.updatedAt,
  };
}

function formatRateLabel(rate: number): string {
  return `${Number.isInteger(rate) ? rate : Number(rate.toFixed(2))}x`;
}

/** Compact remote playback control panel for controlling a paired device in real time. */
export function RemoteControlPanel(props: {
  initialDeviceId?: string | null;
  currentVideo?: () => { videoId: string; title: string; positionSec?: number } | null;
  onClose: () => void;
}) {
  const selectedId = signal<string | null>(props.initialDeviceId ?? null);

  const targets = () => resolveRemoteTargets(remotePlaybackStates(), mirrorSnapshot());
  const activeTarget = (): RemoteControlTarget | null => {
    const list = targets();
    if (list.length === 0) return null;
    const chosen = selectedId();
    return list.find((t) => t.deviceId === chosen) ?? list[0]!;
  };

  return (
    <If when={activeTarget()}>
      {(getTarget) => {
        const t = () => getTarget();
        const m = () => shellT();
        const curVideo = () => props.currentVideo?.() ?? null;

        return (
          <View class="mt-1.5 rounded-lg border border-line bg-surface p-3 shadow-sm">
            <View class="flex-row items-center justify-between gap-2">
              <View class="min-w-0 flex-1 flex-row items-center gap-2">
                <Icon name="smartphone" size={14} tone="brand" />
                <Text class="truncate text-xs font-semibold text-foreground">
                  {t().deviceName}
                </Text>
                <Text class="rounded bg-well px-1.5 py-0.5 font-mono text-[10px] text-muted-foreground">
                  {formatRateLabel(t().rate)}
                </Text>
              </View>

              <If when={targets().length > 1}>
                <View class="flex-row items-center gap-1">
                  <Each of={targets()} key={(peer) => peer.deviceId}>
                    {(peer) => (
                      <Button
                        onPress={() => selectedId.set(peer().deviceId)}
                        class={`rounded px-1.5 py-0.5 text-[11px] ${
                          peer().deviceId === t().deviceId
                            ? "bg-brand text-white"
                            : "bg-well text-muted-foreground"
                        }`}
                      >
                        <Text
                          class={`text-[11px] font-medium ${
                            peer().deviceId === t().deviceId
                              ? "text-white"
                              : "text-muted-foreground"
                          }`}
                        >
                          {peer().deviceName}
                        </Text>
                      </Button>
                    )}
                  </Each>
                </View>
              </If>

              <Button
                onPress={props.onClose}
                accessibilityLabel={m().close}
                class="rounded p-1 hover:bg-well active:opacity-80"
              >
                <Icon name="x" size={12} tone="muted-foreground" />
              </Button>
            </View>

            <View class="mt-2 flex-row items-center justify-between gap-2">
              <Text class="min-w-0 flex-1 truncate text-xs text-foreground">
                {t().title || t().videoId || m().remoteIdle}
              </Text>
              <Text class="shrink-0 font-mono text-xs tabular-nums text-muted-foreground">
                {formatPlaybackTimestamp(t().positionSec)}
                {t().durationSec && t().durationSec! > 0
                  ? ` / ${formatPlaybackTimestamp(t().durationSec!)}`
                  : ""}
              </Text>
            </View>

            <View class="mt-2.5 flex-row flex-wrap items-center justify-between gap-2">
              <View class="flex-row items-center gap-1.5">
                <Button
                  onPress={() => sendRemoteCommand(t().deviceId, "prevSentence")}
                  accessibilityLabel={m().remotePrevSentence}
                  class="rounded-md border border-line bg-well p-1.5 hover:bg-well/80 active:opacity-80"
                >
                  <Icon name="skip-back" size={13} />
                </Button>
                <Button
                  onPress={() => sendRemoteCommand(t().deviceId, "togglePlay")}
                  accessibilityLabel={m().remotePlayPause}
                  class="rounded-md bg-brand px-3 py-1.5 active:opacity-80"
                >
                  <Icon
                    name={t().isPlaying ? "pause" : "play"}
                    size={13}
                    color="#ffffff"
                  />
                </Button>
                <Button
                  onPress={() => sendRemoteCommand(t().deviceId, "nextSentence")}
                  accessibilityLabel={m().remoteNextSentence}
                  class="rounded-md border border-line bg-well p-1.5 hover:bg-well/80 active:opacity-80"
                >
                  <Icon name="skip-forward" size={13} />
                </Button>
                <Button
                  onPress={() => sendRemoteCommand(t().deviceId, "toggleABLoop")}
                  accessibilityLabel={m().remoteABLoop}
                  class={`flex-row items-center gap-1 rounded-md border px-2 py-1 active:opacity-80 ${
                    t().abLoopActive
                      ? "border-brand bg-brand-soft"
                      : "border-line bg-well"
                  }`}
                >
                  <Icon
                    name="repeat"
                    size={12}
                    tone={t().abLoopActive ? "brand" : "muted-foreground"}
                  />
                  <Text
                    class={`text-[11px] font-medium ${
                      t().abLoopActive ? "text-brand" : "text-muted-foreground"
                    }`}
                  >
                    {m().remoteABLoop}
                  </Text>
                </Button>
              </View>

              <View class="flex-row items-center gap-1">
                {REMOTE_RATES.map((r) => (
                  <Button
                    onPress={() =>
                      sendRemoteCommand(t().deviceId, "setRate", { rate: r })
                    }
                    class={`rounded-md border px-2 py-1 active:opacity-80 ${
                      Math.abs(t().rate - r) < 0.05
                        ? "border-brand bg-brand-soft"
                        : "border-line bg-well"
                    }`}
                  >
                    <Text
                      class={`font-mono text-[11px] font-medium ${
                        Math.abs(t().rate - r) < 0.05
                          ? "text-brand"
                          : "text-muted-foreground"
                      }`}
                    >
                      {formatRateLabel(r)}
                    </Text>
                  </Button>
                ))}
              </View>
            </View>

            <If when={curVideo()}>
              {(getVideo) => (
                <View class="mt-2.5 flex-row items-center justify-end border-t border-line/60 pt-2">
                  <Button
                    onPress={() => {
                      const v = getVideo();
                      sendRemoteCommand(t().deviceId, "openVideo", {
                        videoId: v.videoId,
                        positionSec: v.positionSec,
                      });
                      showToast(m().remotePushedToast(t().deviceName), "info");
                    }}
                    class="flex-row items-center gap-1.5 rounded-md border border-brand/30 bg-brand-soft px-2.5 py-1 active:opacity-80"
                  >
                    <Icon name="cast" size={12} tone="brand" />
                    <Text class="text-xs font-medium text-brand">
                      {m().remotePushCurrentVideo}
                    </Text>
                  </Button>
                </View>
              )}
            </If>
          </View>
        );
      }}
    </If>
  );
}
