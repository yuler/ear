import { signal } from "nsh";
import type { PlaybackRate } from "../player";
import { PLAYBACK_RATES } from "../views/sentencePlayer";
import type { DeviceRole } from "./service";

export type RemoteAction =
  | "play"
  | "pause"
  | "togglePlay"
  | "seek"
  | "nextSentence"
  | "prevSentence"
  | "setRate"
  | "toggleABLoop"
  | "openVideo";

export interface RemoteControlCommand {
  commandId: string;
  fromDeviceId: string;
  fromDeviceName: string;
  targetDeviceId: string;
  action: RemoteAction;
  positionSec?: number | null;
  rate?: number | null;
  videoId?: string | null;
  sentAt: number;
}

export interface RemotePlaybackState {
  deviceId: string;
  deviceName: string;
  role: DeviceRole;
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

export interface RemoteCommandParams {
  positionSec?: number | null;
  rate?: number | null;
  videoId?: string | null;
}

export const remotePlaybackStates = signal<RemotePlaybackState[]>([]);
export const lastIncomingRemoteCommand = signal<RemoteControlCommand | null>(null);

type RemoteCommandHandler = (command: RemoteControlCommand) => void;
const commandHandlers = new Set<RemoteCommandHandler>();

/** Subscribe to incoming remote control commands from `ear serve`. Returns unsubscribe fn. */
export function onIncomingRemoteCommand(handler: RemoteCommandHandler): () => void {
  commandHandlers.add(handler);
  return () => {
    commandHandlers.delete(handler);
  };
}

export function dispatchIncomingRemoteCommand(command: RemoteControlCommand): void {
  lastIncomingRemoteCommand.set(command);
  for (const handler of commandHandlers) {
    try {
      handler(command);
    } catch {
      // keep other handlers running
    }
  }
}

export function setRemotePlaybackStates(states: RemotePlaybackState[]): void {
  remotePlaybackStates.set(states);
}

function generateCommandId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `cmd-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
}

/** Build a wire-compatible RemoteControlCommand payload. */
export function buildRemoteCommand(opts: {
  fromDeviceId: string;
  fromDeviceName: string;
  targetDeviceId: string;
  action: RemoteAction;
  positionSec?: number | null;
  rate?: number | null;
  videoId?: string | null;
  commandId?: string;
  sentAt?: number;
}): RemoteControlCommand {
  const command: RemoteControlCommand = {
    commandId: opts.commandId ?? generateCommandId(),
    fromDeviceId: opts.fromDeviceId,
    fromDeviceName: opts.fromDeviceName,
    targetDeviceId: opts.targetDeviceId,
    action: opts.action,
    sentAt: opts.sentAt ?? Math.floor(Date.now() / 1000),
  };
  if (opts.positionSec !== undefined && opts.positionSec !== null) {
    command.positionSec = opts.positionSec;
  }
  if (opts.rate !== undefined && opts.rate !== null) {
    command.rate = opts.rate;
  }
  if (opts.videoId !== undefined && opts.videoId !== null) {
    command.videoId = opts.videoId;
  }
  return command;
}

/** Filter out this device and sort playing devices first, then most recently updated. */
export function remotePeerPlaybackStates(
  states: RemotePlaybackState[],
  localDeviceId?: string | null,
): RemotePlaybackState[] {
  return states
    .filter((s) => Boolean(s.deviceId) && s.deviceId !== localDeviceId)
    .sort((a, b) => {
      if (a.isPlaying !== b.isPlaying) return a.isPlaying ? -1 : 1;
      return b.updatedAt - a.updatedAt;
    });
}

/** Clamp a remote playback rate to the supported [0.5, 2.0] range and snap to a Desktop PlaybackRate. */
export function clampAndSnapPlaybackRate(rawRate: number): PlaybackRate {
  const clamped = Math.max(0.5, Math.min(2.0, rawRate));
  let best: PlaybackRate = PLAYBACK_RATES[0]!;
  let bestDist = Math.abs(clamped - best);
  for (const candidate of PLAYBACK_RATES) {
    const dist = Math.abs(clamped - candidate);
    if (dist < bestDist) {
      best = candidate;
      bestDist = dist;
    }
  }
  return best;
}
