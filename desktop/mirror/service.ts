import { signal } from "nsh";
import process, { type ChildProcess } from "process";
import { libraryRoot } from "../library/paths";
import { earBinaryCandidates } from "../youtube/earClient";
import { isNativeHost } from "../youtube/host";
import {
  buildRemoteCommand,
  dispatchIncomingRemoteCommand,
  lastIncomingRemoteCommand,
  onIncomingRemoteCommand,
  remotePlaybackStates,
  setRemotePlaybackStates,
  type RemoteAction,
  type RemoteCommandParams,
  type RemoteControlCommand,
  type RemotePlaybackState,
} from "./remote";

export {
  buildRemoteCommand,
  lastIncomingRemoteCommand,
  onIncomingRemoteCommand,
  remotePlaybackStates,
  type RemoteAction,
  type RemoteCommandParams,
  type RemoteControlCommand,
  type RemotePlaybackState,
};

export type DeviceRole = "hub" | "mobile";

export type EndpointKind = "bonjour" | "lan" | "tailscale" | "manual";

export interface DeviceEndpoint {
  kind: EndpointKind;
  scheme: "http" | "https";
  host: string;
  port: number;
  label?: string | null;
}

export function formatEndpointUrl(ep: DeviceEndpoint): string {
  const isDefaultPort =
    (ep.scheme === "http" && ep.port === 80) ||
    (ep.scheme === "https" && ep.port === 443);
  return isDefaultPort
    ? `${ep.scheme}://${ep.host}`
    : `${ep.scheme}://${ep.host}:${ep.port}`;
}

export interface MirrorDeviceVideo {
  videoId: string;
  title: string;
  thumbnailUrl: string;
  url?: string | null;
  durationMs?: number | null;
  hasCaptions: boolean;
  hasSecondaryCaptions: boolean;
  subtitleLabel?: string | null;
  subtitleIsAuto?: boolean | null;
  secondarySubtitleLabel?: string | null;
  secondarySubtitleIsAuto?: boolean | null;
  captionsSha256?: string | null;
  secondaryCaptionsSha256?: string | null;
  updatedAt: number;
}

export interface MirrorDevice {
  id: string;
  name: string;
  pairedAt: number;
  lastSeenAt: number;
  syncedCount: number;
  totalCount: number;
  background: boolean;
  online: boolean;
  inventory?: MirrorDeviceVideo[];
  inventoryUpdatedAt?: number | null;
  role?: DeviceRole;
  endpoints?: DeviceEndpoint[];
}

export interface NowPlayingPresence {
  deviceId: string;
  deviceName: string;
  role: DeviceRole;
  videoId: string;
  title: string;
  positionSec: number;
  durationSec?: number | null;
  isPlaying: boolean;
  updatedAt: number;
}

export interface MirrorServerSnapshot {
  serverId: string;
  serverName: string;
  shortName: string;
  host: string;
  port: number;
  code: string;
  codeExpiresAt: number;
  pairUrl: string;
  pairLocked?: boolean;
  pairLockedUntil?: number | null;
  pairAttemptsRemaining?: number;
  libraryCount: number;
  devices: MirrorDevice[];
  groupId?: string;
  groupName?: string;
  groupKeyVersion?: number;
  role?: DeviceRole;
  endpoints?: DeviceEndpoint[];
  manualEndpoint?: string | null;
  revokedDeviceIds?: string[];
  activeSessions?: NowPlayingPresence[];
}

export type ServeEvent =
  | { type: "ready"; state: MirrorServerSnapshot }
  | { type: "state"; state: MirrorServerSnapshot }
  | { type: "error"; message: string }
  | { type: "remote_command"; command: RemoteControlCommand }
  | { type: "remote_states"; states: RemotePlaybackState[] };

export const mirrorRunning = signal(false);
export const mirrorStarting = signal(false);
export const mirrorSnapshot = signal<MirrorServerSnapshot | null>(null);
export const mirrorError = signal<string | null>(null);

let activeChild: ChildProcess | null = null;

/** Parse a single NDJSON line emitted by `ear serve`. */
export function parseServeEventLine(line: string): ServeEvent | null {
  const trimmed = line.trim();
  if (!trimmed.startsWith("{")) return null;
  try {
    const parsed = JSON.parse(trimmed) as {
      type?: string;
      state?: MirrorServerSnapshot;
      message?: string;
      command?: RemoteControlCommand;
      states?: RemotePlaybackState[];
    };
    if ((parsed.type === "ready" || parsed.type === "state") && parsed.state) {
      return { type: parsed.type, state: parsed.state };
    }
    if (parsed.type === "error" && typeof parsed.message === "string") {
      return { type: "error", message: parsed.message };
    }
    if (
      parsed.type === "remote_command" &&
      parsed.command &&
      typeof parsed.command === "object"
    ) {
      return { type: "remote_command", command: parsed.command };
    }
    if (parsed.type === "remote_states" && Array.isArray(parsed.states)) {
      return { type: "remote_states", states: parsed.states };
    }
  } catch {
    // ignore non-JSON log lines
  }
  return null;
}

function sendControlCommand(payload: Record<string, unknown>): void {
  if (!activeChild) return;
  try {
    activeChild.write(`${JSON.stringify(payload)}\n`);
  } catch {
    // child may have exited
  }
}

/** Start `ear serve` without `--port` so the CLI probes 32783–32798 and remembers the bind. */
export function startMirrorServer(): void {
  if (mirrorRunning() || mirrorStarting()) return;
  if (!isNativeHost() || typeof process.spawn !== "function") {
    mirrorError.set("LAN mirror service is only available in the native desktop app.");
    return;
  }

  mirrorError.set(null);
  mirrorStarting.set(true);

  let libDir: string | null = null;
  try {
    libDir = libraryRoot();
  } catch {
    libDir = null;
  }

  const args = ["serve", "--json", "--control-stdin"];
  if (libDir) {
    args.push("--library-dir", libDir);
  }

  const candidates = earBinaryCandidates();
  let launched: ChildProcess | null = null;
  let lastErr: unknown = null;

  for (const bin of candidates) {
    try {
      launched = process.spawn(bin, args, { stdin: "pipe", lines: true });
      break;
    } catch (err) {
      lastErr = err;
    }
  }

  if (!launched) {
    mirrorStarting.set(false);
    mirrorError.set(
      lastErr instanceof Error ? lastErr.message : "Failed to launch ear serve",
    );
    return;
  }

  const child = launched;
  activeChild = child;

  child.on("stdout", (line) => {
    const ev = parseServeEventLine(line);
    if (!ev) return;
    if (ev.type === "ready" || ev.type === "state") {
      mirrorSnapshot.set(ev.state);
      mirrorStarting.set(false);
      mirrorRunning.set(true);
      mirrorError.set(null);
    } else if (ev.type === "error") {
      mirrorError.set(ev.message);
    } else if (ev.type === "remote_command") {
      dispatchIncomingRemoteCommand(ev.command);
    } else if (ev.type === "remote_states") {
      setRemotePlaybackStates(ev.states);
    }
  });

  child.on("stderr", (line) => {
    const trimmed = line.trim();
    if (trimmed && !mirrorRunning()) {
      mirrorError.set(trimmed);
    }
  });

  child.on("exit", (res) => {
    if (activeChild === child) {
      activeChild = null;
    }
    mirrorStarting.set(false);
    mirrorRunning.set(false);
    setRemotePlaybackStates([]);
    if (res.code && res.code !== 0 && !mirrorError()) {
      mirrorError.set(res.error || `ear serve exited with code ${res.code}`);
    }
  });
}

export function stopMirrorServer(): void {
  if (!activeChild) {
    mirrorRunning.set(false);
    mirrorStarting.set(false);
    return;
  }
  const child = activeChild;
  activeChild = null;
  try {
    child.write(`${JSON.stringify({ cmd: "stop" })}\n`);
  } catch {
    // ignore
  }
  try {
    child.kill();
  } catch {
    // ignore
  }
  mirrorRunning.set(false);
  mirrorStarting.set(false);
}

export function refreshMirrorCode(): void {
  sendControlCommand({ cmd: "refresh_code" });
}

export function removeMirrorDevice(deviceId: string): void {
  sendControlCommand({ cmd: "remove_device", deviceId });
}

export function resetMirrorGroupKey(): void {
  sendControlCommand({ cmd: "reset_group_key" });
}

export function setMirrorManualEndpoint(url: string): void {
  sendControlCommand({ cmd: "set_manual_endpoint", url: url.trim() });
}

export function setMirrorNowPlaying(presence: NowPlayingPresence | null): void {
  sendControlCommand({ cmd: "set_now_playing", nowPlaying: presence });
}

export function sendRemoteCommand(
  targetDeviceId: string,
  action: RemoteAction,
  params?: RemoteCommandParams,
): RemoteControlCommand {
  const snap = mirrorSnapshot();
  const command = buildRemoteCommand({
    fromDeviceId: snap?.serverId || "desktop-local",
    fromDeviceName: snap?.serverName || "Desktop",
    targetDeviceId,
    action,
    positionSec: params?.positionSec,
    rate: params?.rate,
    videoId: params?.videoId,
  });
  sendControlCommand({ cmd: "send_remote_command", command });
  return command;
}

export function publishRemotePlaybackState(state: RemotePlaybackState | null): void {
  sendControlCommand({ cmd: "publish_remote_state", state });
}
