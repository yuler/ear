import { signal } from "nsh";
import process, { type ChildProcess } from "process";
import type { CastDeviceRecord } from "../store";
import { settings, updateSettings } from "../ui/settings";
import { earBinaryCandidates } from "../youtube/earClient";
import { isNativeHost } from "../youtube/host";

export type CastDevice = CastDeviceRecord;

export type CastTransportState =
  | "IDLE"
  | "TRANSITIONING"
  | "PLAYING"
  | "PAUSED"
  | "STOPPED";

export interface CastSnapshot {
  connected: boolean;
  device: CastDevice | null;
  videoId: string | null;
  title: string | null;
  transportState: CastTransportState;
  positionSec: number;
  durationSec: number;
  volume: number;
  muted: boolean;
  hasSubtitles: boolean;
}

export type CastDaemonEvent =
  | { type: "ready"; host: string; port: number }
  | { type: "devices"; devices: CastDevice[] }
  | { type: "manualDevice"; device: CastDevice }
  | { type: "state"; state: CastSnapshot }
  | { type: "error"; message: string };

export const INITIAL_CAST_STATE: CastSnapshot = {
  connected: false,
  device: null,
  videoId: null,
  title: null,
  transportState: "IDLE",
  positionSec: 0,
  durationSec: 0,
  volume: 50,
  muted: false,
  hasSubtitles: false,
};

export const castDevices = signal<CastDevice[]>([]);
export const castState = signal<CastSnapshot>({ ...INITIAL_CAST_STATE });
export const castDiscovering = signal(false);
export const castConnecting = signal(false);
export const castError = signal<string | null>(null);

let activeChild: ChildProcess | null = null;
let daemonReady = false;
let pendingCommands: Record<string, unknown>[] = [];
let manualDeviceResolvers: Array<(dev: CastDevice) => void> = [];

/** Parse one NDJSON event line emitted by `ear cast --json --control-stdin`. */
export function parseCastEventLine(line: string): CastDaemonEvent | null {
  const trimmed = line.trim();
  if (!trimmed.startsWith("{")) return null;
  try {
    const parsed = JSON.parse(trimmed) as Record<string, unknown>;
    if (
      parsed.type === "ready" &&
      typeof parsed.host === "string" &&
      typeof parsed.port === "number"
    ) {
      return { type: "ready", host: parsed.host, port: parsed.port };
    }
    if (parsed.type === "devices" && Array.isArray(parsed.devices)) {
      return { type: "devices", devices: parsed.devices as CastDevice[] };
    }
    if (
      parsed.type === "manualDevice" &&
      parsed.device &&
      typeof parsed.device === "object"
    ) {
      return { type: "manualDevice", device: parsed.device as CastDevice };
    }
    if (
      parsed.type === "state" &&
      parsed.state &&
      typeof parsed.state === "object"
    ) {
      return { type: "state", state: parsed.state as CastSnapshot };
    }
    if (parsed.type === "error" && typeof parsed.message === "string") {
      return { type: "error", message: parsed.message };
    }
  } catch {
    // ignore non-JSON log lines
  }
  return null;
}

/** Merge remembered TV first (if any) and deduplicate discovered DLNA TVs by id. */
export function mergeCastDeviceList(
  discovered: CastDevice[],
  remembered: CastDevice | null,
): CastDevice[] {
  const out: CastDevice[] = [];
  const seen = new Set<string>();
  if (remembered) {
    const live = discovered.find((d) => d.id === remembered.id);
    out.push(live ?? remembered);
    seen.add(remembered.id);
  }
  for (const dev of discovered) {
    if (!seen.has(dev.id)) {
      seen.add(dev.id);
      out.push(dev);
    }
  }
  return out;
}

function writeRawCommand(payload: Record<string, unknown>): void {
  if (!activeChild) return;
  try {
    activeChild.write(`${JSON.stringify(payload)}\n`);
  } catch {
    // child exited
  }
}

function sendCommand(payload: Record<string, unknown>): boolean {
  if (!ensureCastDaemon()) return false;
  if (!daemonReady) {
    pendingCommands.push(payload);
    return true;
  }
  writeRawCommand(payload);
  return true;
}

function flushPendingCommands(): void {
  const queued = pendingCommands;
  pendingCommands = [];
  for (const cmd of queued) {
    writeRawCommand(cmd);
  }
}

export function ensureCastDaemon(): boolean {
  if (activeChild) return true;
  if (!isNativeHost() || typeof process.spawn !== "function") {
    castError.set("DLNA TV casting is only available in the native desktop app.");
    return false;
  }

  castError.set(null);
  daemonReady = false;

  const args = ["cast", "--json", "--control-stdin"];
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
    castError.set(
      lastErr instanceof Error ? lastErr.message : "Failed to launch ear cast",
    );
    return false;
  }

  const child = launched;
  activeChild = child;

  child.on("stdout", (line: string) => {
    const ev = parseCastEventLine(line);
    if (!ev) return;

    if (ev.type === "ready") {
      daemonReady = true;
      flushPendingCommands();
    } else if (ev.type === "devices") {
      castDiscovering.set(false);
      castDevices.set(ev.devices);
    } else if (ev.type === "manualDevice") {
      const existing = castDevices();
      if (!existing.some((d) => d.id === ev.device.id)) {
        castDevices.set([...existing, ev.device]);
      }
      const resolvers = manualDeviceResolvers;
      manualDeviceResolvers = [];
      for (const fn of resolvers) fn(ev.device);
    } else if (ev.type === "state") {
      castConnecting.set(false);
      castError.set(null);
      castState.set(ev.state);
      if (ev.state.connected && ev.state.device) {
        updateSettings({ lastCastDevice: ev.state.device });
      }
    } else if (ev.type === "error") {
      castDiscovering.set(false);
      castConnecting.set(false);
      castError.set(ev.message);
    }
  });

  child.on("exit", () => {
    if (activeChild === child) {
      activeChild = null;
    }
    daemonReady = false;
    pendingCommands = [];
    castDiscovering.set(false);
    castConnecting.set(false);
    if (castState().connected) {
      castState.set({ ...INITIAL_CAST_STATE });
    }
  });

  return true;
}

export function discoverCastDevices(timeoutMs = 2500): void {
  castError.set(null);
  castDiscovering.set(true);
  if (!sendCommand({ cmd: "discover", timeoutMs })) {
    castDiscovering.set(false);
  }
}

export function addManualCastDevice(
  url: string,
  onResolved?: (device: CastDevice) => void,
): void {
  const trimmed = url.trim();
  if (!trimmed) return;
  castError.set(null);
  if (onResolved) {
    manualDeviceResolvers.push(onResolved);
  }
  sendCommand({ cmd: "addManual", url: trimmed });
}

export function startCasting(opts: {
  device: CastDevice;
  videoPath: string;
  captionsPath?: string | null;
  videoId: string;
  title: string;
  startSec?: number;
}): void {
  castError.set(null);
  castConnecting.set(true);
  updateSettings({ lastCastDevice: opts.device });
  sendCommand({
    cmd: "cast",
    device: opts.device,
    video_path: opts.videoPath,
    captions_path: opts.captionsPath ?? null,
    video_id: opts.videoId,
    title: opts.title,
    start_sec: opts.startSec ?? 0,
  });
}

export function castPlay(): void {
  sendCommand({ cmd: "play" });
}

export function castPause(): void {
  sendCommand({ cmd: "pause" });
}

export function castSeek(seconds: number): void {
  const clamped = Math.max(0, seconds);
  castState.set({ ...castState(), positionSec: clamped });
  sendCommand({ cmd: "seek", seconds: clamped });
}

export function castSetVolume(level: number): void {
  const clamped = Math.max(0, Math.min(100, Math.round(level)));
  castState.set({ ...castState(), volume: clamped });
  sendCommand({ cmd: "volume", level: clamped });
}

export function castSetMute(muted: boolean): void {
  castState.set({ ...castState(), muted });
  sendCommand({ cmd: "mute", muted });
}

export function stopCasting(): void {
  castConnecting.set(false);
  if (activeChild) {
    sendCommand({ cmd: "stop" });
  }
  const lastPos = castState().positionSec;
  castState.set({ ...INITIAL_CAST_STATE, positionSec: lastPos });
}

export function getRememberedCastDevice(): CastDevice | null {
  return settings().lastCastDevice ?? null;
}

export function shutdownCastDaemon(): void {
  if (!activeChild) return;
  try {
    writeRawCommand({ cmd: "quit" });
    activeChild.kill();
  } catch {
    // ignore
  }
  activeChild = null;
  daemonReady = false;
  pendingCommands = [];
  castState.set({ ...INITIAL_CAST_STATE });
}
