import { signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import {
  mirrorSnapshot,
  remotePlaybackStates,
  type MirrorServerSnapshot,
  type NowPlayingPresence,
} from "../mirror/service";
import { Icon } from "../ui/Icon";
import { shellT } from "../ui/shellI18n";
import { RemoteControlPanel, resolveRemoteTargets } from "./RemoteControlPanel";

/** Format playback seconds into `m:ss` or `h:mm:ss`. */
export function formatPlaybackTimestamp(seconds: number): string {
  const total = Math.max(0, Math.floor(Number.isFinite(seconds) ? seconds : 0));
  const hours = Math.floor(total / 3600);
  const mins = Math.floor((total % 3600) / 60);
  const secs = total % 60;
  if (hours > 0) {
    return `${hours}:${mins.toString().padStart(2, "0")}:${secs.toString().padStart(2, "0")}`;
  }
  return `${mins}:${secs.toString().padStart(2, "0")}`;
}

/** Return remote group sessions (excluding this device), playing sessions first. */
export function remoteActiveSessions(
  snapshot: MirrorServerSnapshot | null,
): NowPlayingPresence[] {
  if (!snapshot?.activeSessions?.length) return [];
  return snapshot.activeSessions
    .filter((s) => s.deviceId !== snapshot.serverId && Boolean(s.videoId))
    .sort((a, b) => {
      if (a.isPlaying !== b.isPlaying) return a.isPlaying ? -1 : 1;
      return b.updatedAt - a.updatedAt;
    });
}

function sessionDismissKey(s: NowPlayingPresence): string {
  return `${s.deviceId}:${s.videoId}`;
}

/** Compact banner shown when another paired device in the group is actively studying a video. */
export function HandoffBanner(props: {
  hasLocalEntry: (videoId: string) => boolean;
  onContinue: (session: NowPlayingPresence) => void;
  currentVideo?: () => { videoId: string; title: string; positionSec?: number } | null;
}) {
  const dismissed = signal<Set<string>>(new Set());
  const remoteOpen = signal(false);

  const remoteTargets = () =>
    resolveRemoteTargets(remotePlaybackStates(), mirrorSnapshot());

  const activeSession = (): NowPlayingPresence | null => {
    const sessions = remoteActiveSessions(mirrorSnapshot());
    const hidden = dismissed();
    const fromPresence = sessions.find((s) => !hidden.has(sessionDismissKey(s)));
    if (fromPresence) return fromPresence;
    const fromRemote = remoteTargets().find(
      (t) => Boolean(t.videoId) && !hidden.has(`${t.deviceId}:${t.videoId ?? ""}`),
    );
    if (!fromRemote) return null;
    return {
      deviceId: fromRemote.deviceId,
      deviceName: fromRemote.deviceName,
      role: "mobile",
      videoId: fromRemote.videoId ?? "",
      title: fromRemote.title ?? "",
      positionSec: fromRemote.positionSec,
      durationSec: fromRemote.durationSec,
      isPlaying: fromRemote.isPlaying,
      updatedAt: fromRemote.updatedAt,
    };
  };

  const dismiss = (session: NowPlayingPresence) => {
    const next = new Set(dismissed());
    next.add(sessionDismissKey(session));
    dismissed.set(next);
    remoteOpen.set(false);
  };

  return (
    <If when={activeSession()}>
      {(getSession) => {
        const s = () => getSession();
        const m = () => shellT();
        const availableLocally = () => props.hasLocalEntry(s().videoId);
        const statusText = () =>
          s().isPlaying
            ? m().handoffPlayingOn(s().deviceName)
            : m().handoffPausedOn(s().deviceName);

        return (
          <View class="mx-auto w-full max-w-[1440px] px-4 pt-2">
            <View class="flex-row items-center justify-between gap-3 rounded-lg border border-brand/30 bg-brand-soft px-3 py-2">
              <View class="min-w-0 flex-1 flex-row items-center gap-2">
                <Icon name="smartphone" size={14} tone="brand" />
                <Text class="shrink-0 text-xs font-semibold text-brand">
                  {statusText()}
                </Text>
                <Text class="text-xs text-muted-foreground">·</Text>
                <Text class="min-w-0 flex-1 truncate text-xs font-medium text-foreground">
                  {s().title || s().videoId}
                </Text>
                <Text class="shrink-0 font-mono text-xs tabular-nums text-muted-foreground">
                  {formatPlaybackTimestamp(s().positionSec)}
                </Text>
              </View>
              <View class="shrink-0 flex-row items-center gap-1.5">
                <If when={remoteTargets().length > 0}>
                  <Button
                    onPress={() => remoteOpen.set(!remoteOpen())}
                    class={`flex-row items-center gap-1 rounded-md border px-2 py-1 active:opacity-80 ${
                      remoteOpen()
                        ? "border-brand bg-brand text-white"
                        : "border-brand/30 bg-surface"
                    }`}
                  >
                    <Icon
                      name="sliders"
                      size={12}
                      color={remoteOpen() ? "#ffffff" : undefined}
                      tone={remoteOpen() ? undefined : "brand"}
                    />
                    <Text
                      class={`text-xs font-medium ${
                        remoteOpen() ? "text-white" : "text-brand"
                      }`}
                    >
                      {m().remoteControl}
                    </Text>
                  </Button>
                </If>
                <Button
                  onPress={() => props.onContinue(s())}
                  class={`rounded-md px-2.5 py-1 active:opacity-80 ${
                    availableLocally()
                      ? "bg-brand"
                      : "border border-line bg-well opacity-80"
                  }`}
                >
                  <Text
                    class={`text-xs font-medium ${
                      availableLocally() ? "text-white" : "text-muted-foreground"
                    }`}
                  >
                    {m().handoffContinueHere}
                  </Text>
                </Button>
                <Button
                  onPress={() => dismiss(s())}
                  accessibilityLabel={m().dismiss}
                  class="rounded-md p-1 hover:bg-brand/15 active:opacity-80"
                >
                  <Icon name="x" size={13} tone="muted-foreground" />
                </Button>
              </View>
            </View>
            <If when={remoteOpen()}>
              <RemoteControlPanel
                initialDeviceId={s().deviceId}
                currentVideo={props.currentVideo}
                onClose={() => remoteOpen.set(false)}
              />
            </If>
          </View>
        );
      }}
    </If>
  );
}

/** Compact pill inside the player indicating progress was restored from another device. */
export function SyncedProgressNotice(props: {
  notice: () => { deviceName: string; positionSec: number } | null;
  onDismiss: () => void;
}) {
  return (
    <If when={props.notice()}>
      {(getNotice) => (
        <View class="shrink-0 bg-well/65 px-4 pt-2">
          <View class="flex-row items-center justify-between gap-2 rounded-lg border border-brand/25 bg-brand-soft px-3 py-1.5">
            <View class="min-w-0 flex-1 flex-row items-center gap-2">
              <Icon name="smartphone" size={13} tone="brand" />
              <Text class="truncate text-xs font-medium text-foreground">
                {shellT().resumedFromDevice(
                  getNotice().deviceName,
                  formatPlaybackTimestamp(getNotice().positionSec),
                )}
              </Text>
            </View>
            <Button
              onPress={props.onDismiss}
              accessibilityLabel={shellT().dismiss}
              class="rounded p-0.5 hover:bg-brand/15 active:opacity-80"
            >
              <Icon name="x" size={12} tone="muted-foreground" />
            </Button>
          </View>
        </View>
      )}
    </If>
  );
}
