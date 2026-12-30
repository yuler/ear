import { exists, mkdir, readFile, writeFile } from "fs/promises";
import { dirname, join } from "path";
import { resolveDataDirOrNull } from "../env";

export interface StudyProgressRecord {
  positionSec: number;
  durationSec: number;
  sentenceIndex: number;
  totalSentences: number;
  updatedAt: number;
  deviceId: string;
  deviceName: string;
}

export interface CompletedRecord {
  value: boolean;
  updatedAt: number;
}

export interface BoolPresenceRecord {
  present: boolean;
  updatedAt: number;
}

export interface NoteRecord {
  text: string;
  deleted: boolean;
  updatedAt: number;
}

export interface SyncedStudyState {
  videoId: string;
  progress: StudyProgressRecord | null;
  completed: CompletedRecord;
  bookmarks: Record<string, BoolPresenceRecord>;
  starredWords: Record<string, BoolPresenceRecord>;
  notes: Record<string, NoteRecord>;
  updatedAt: number;
}

export interface StudyFileIO {
  exists: (path: string) => Promise<boolean>;
  mkdir: (path: string, opts?: { recursive?: boolean }) => Promise<unknown>;
  readFile: (path: string, encoding: "utf8") => Promise<string>;
  writeFile: (path: string, data: string) => Promise<unknown>;
}

const DEFAULT_IO: StudyFileIO = {
  exists,
  mkdir,
  readFile,
  writeFile,
};

export function nowEpochSec(): number {
  return Math.floor(Date.now() / 1000);
}

/** Normalize a word token for cross-device starred-word keys. */
export function normalizeStudyWord(raw: string): string {
  return raw
    .trim()
    .replace(/^[^a-zA-Z0-9\u3040-\u30ff\u3400-\u9fff]+|[^a-zA-Z0-9\u3040-\u30ff\u3400-\u9fff]+$/g, "")
    .toLowerCase();
}

export function emptyStudyState(videoId: string): SyncedStudyState {
  return {
    videoId,
    progress: null,
    completed: { value: false, updatedAt: 0 },
    bookmarks: {},
    starredWords: {},
    notes: {},
    updatedAt: 0,
  };
}

function asFiniteNumber(value: unknown, fallback = 0): number {
  return typeof value === "number" && Number.isFinite(value) ? value : fallback;
}

function asInt(value: unknown, fallback = 0): number {
  return Math.trunc(asFiniteNumber(value, fallback));
}

function normalizeProgress(raw: unknown): StudyProgressRecord | null {
  if (!raw || typeof raw !== "object") return null;
  const obj = raw as Record<string, unknown>;
  return {
    positionSec: Math.max(0, asFiniteNumber(obj.positionSec, 0)),
    durationSec: Math.max(0, asFiniteNumber(obj.durationSec, 0)),
    sentenceIndex: Math.max(0, asInt(obj.sentenceIndex, 0)),
    totalSentences: Math.max(0, asInt(obj.totalSentences, 0)),
    updatedAt: asInt(obj.updatedAt, 0),
    deviceId: typeof obj.deviceId === "string" ? obj.deviceId : "",
    deviceName: typeof obj.deviceName === "string" ? obj.deviceName : "",
  };
}

function normalizeCompleted(raw: unknown): CompletedRecord {
  if (!raw || typeof raw !== "object") {
    return { value: false, updatedAt: 0 };
  }
  const obj = raw as Record<string, unknown>;
  return {
    value: Boolean(obj.value),
    updatedAt: asInt(obj.updatedAt, 0),
  };
}

function normalizeBoolMap(raw: unknown): Record<string, BoolPresenceRecord> {
  if (!raw || typeof raw !== "object") return {};
  const out: Record<string, BoolPresenceRecord> = {};
  for (const [key, val] of Object.entries(raw as Record<string, unknown>)) {
    if (!key || !val || typeof val !== "object") continue;
    const obj = val as Record<string, unknown>;
    out[key] = {
      present: Boolean(obj.present),
      updatedAt: asInt(obj.updatedAt, 0),
    };
  }
  return out;
}

function normalizeNoteMap(raw: unknown): Record<string, NoteRecord> {
  if (!raw || typeof raw !== "object") return {};
  const out: Record<string, NoteRecord> = {};
  for (const [key, val] of Object.entries(raw as Record<string, unknown>)) {
    if (!key || !val || typeof val !== "object") continue;
    const obj = val as Record<string, unknown>;
    out[key] = {
      text: typeof obj.text === "string" ? obj.text : "",
      deleted: Boolean(obj.deleted),
      updatedAt: asInt(obj.updatedAt, 0),
    };
  }
  return out;
}

function computeMaxUpdatedAt(state: SyncedStudyState): number {
  let maxTs = state.updatedAt;
  if (state.progress && state.progress.updatedAt > maxTs) {
    maxTs = state.progress.updatedAt;
  }
  if (state.completed.updatedAt > maxTs) {
    maxTs = state.completed.updatedAt;
  }
  for (const rec of Object.values(state.bookmarks)) {
    if (rec.updatedAt > maxTs) maxTs = rec.updatedAt;
  }
  for (const rec of Object.values(state.starredWords)) {
    if (rec.updatedAt > maxTs) maxTs = rec.updatedAt;
  }
  for (const rec of Object.values(state.notes)) {
    if (rec.updatedAt > maxTs) maxTs = rec.updatedAt;
  }
  return maxTs;
}

export function normalizeStudyState(
  raw: Partial<SyncedStudyState> | null | undefined,
  fallbackVideoId: string,
): SyncedStudyState {
  if (!raw || typeof raw !== "object") {
    return emptyStudyState(fallbackVideoId);
  }
  const state: SyncedStudyState = {
    videoId:
      typeof raw.videoId === "string" && raw.videoId
        ? raw.videoId
        : fallbackVideoId,
    progress: normalizeProgress(raw.progress),
    completed: normalizeCompleted(raw.completed),
    bookmarks: normalizeBoolMap(raw.bookmarks),
    starredWords: normalizeBoolMap(raw.starredWords),
    notes: normalizeNoteMap(raw.notes),
    updatedAt: asInt(raw.updatedAt, 0),
  };
  state.updatedAt = computeMaxUpdatedAt(state);
  return state;
}

function mergeProgress(
  local: StudyProgressRecord | null,
  incoming: StudyProgressRecord | null,
): StudyProgressRecord | null {
  if (!local) return incoming;
  if (!incoming) return local;
  if (incoming.updatedAt > local.updatedAt) return incoming;
  if (local.updatedAt > incoming.updatedAt) return local;
  return incoming.deviceId > local.deviceId ? incoming : local;
}

function mergeCompleted(
  local: CompletedRecord,
  incoming: CompletedRecord,
): CompletedRecord {
  if (incoming.updatedAt > local.updatedAt) return incoming;
  if (local.updatedAt > incoming.updatedAt) return local;
  return local.value ? local : incoming;
}

function mergeBoolMap(
  local: Record<string, BoolPresenceRecord>,
  incoming: Record<string, BoolPresenceRecord>,
): Record<string, BoolPresenceRecord> {
  const keys = new Set([...Object.keys(local), ...Object.keys(incoming)]);
  const out: Record<string, BoolPresenceRecord> = {};
  for (const key of keys) {
    const a = local[key];
    const b = incoming[key];
    if (!a) {
      out[key] = b!;
    } else if (!b) {
      out[key] = a;
    } else if (b.updatedAt > a.updatedAt) {
      out[key] = b;
    } else if (a.updatedAt > b.updatedAt) {
      out[key] = a;
    } else {
      out[key] = a.present ? a : b;
    }
  }
  return out;
}

function mergeNoteMap(
  local: Record<string, NoteRecord>,
  incoming: Record<string, NoteRecord>,
): Record<string, NoteRecord> {
  const keys = new Set([...Object.keys(local), ...Object.keys(incoming)]);
  const out: Record<string, NoteRecord> = {};
  for (const key of keys) {
    const a = local[key];
    const b = incoming[key];
    if (!a) {
      out[key] = b!;
    } else if (!b) {
      out[key] = a;
    } else if (b.updatedAt > a.updatedAt) {
      out[key] = b;
    } else if (a.updatedAt > b.updatedAt) {
      out[key] = a;
    } else if (!a.deleted && b.deleted) {
      out[key] = a;
    } else if (a.deleted && !b.deleted) {
      out[key] = b;
    } else {
      out[key] = b.text > a.text ? b : a;
    }
  }
  return out;
}

/** Field-level CRDT merge matching `ear serve` and native macOS/iOS byte-for-byte. */
export function mergeStudyState(
  local: SyncedStudyState,
  incoming: SyncedStudyState,
): SyncedStudyState {
  const merged: SyncedStudyState = {
    videoId: local.videoId || incoming.videoId,
    progress: mergeProgress(local.progress, incoming.progress),
    completed: mergeCompleted(local.completed, incoming.completed),
    bookmarks: mergeBoolMap(local.bookmarks, incoming.bookmarks),
    starredWords: mergeBoolMap(local.starredWords, incoming.starredWords),
    notes: mergeNoteMap(local.notes, incoming.notes),
    updatedAt: Math.max(local.updatedAt, incoming.updatedAt),
  };
  merged.updatedAt = computeMaxUpdatedAt(merged);
  return merged;
}

/** Path to `<dataDir>/study/<videoId>.json`, or `null` when dataDir is unavailable. */
export function studyFilePath(
  videoId: string,
  baseDataDir?: string,
): string | null {
  if (!videoId) return null;
  const dataDir = resolveDataDirOrNull(baseDataDir);
  if (!dataDir) return null;
  return join(dataDir, "study", `${videoId}.json`);
}

function nextTimestamp(prevTs: number | undefined, explicitNowSec?: number): number {
  if (explicitNowSec !== undefined) return explicitNowSec;
  const now = nowEpochSec();
  return prevTs !== undefined && now <= prevTs ? prevTs + 1 : now;
}

export function activeBookmarkIndices(state: SyncedStudyState): Set<number> {
  const out = new Set<number>();
  for (const [key, rec] of Object.entries(state.bookmarks)) {
    if (!rec.present) continue;
    const idx = Number(key);
    if (Number.isInteger(idx) && idx >= 0) out.add(idx);
  }
  return out;
}

export function activeStarredWords(state: SyncedStudyState): Set<string> {
  const out = new Set<string>();
  for (const [word, rec] of Object.entries(state.starredWords)) {
    if (rec.present && word) out.add(word);
  }
  return out;
}

export function activeNotes(state: SyncedStudyState): Record<number, string> {
  const out: Record<number, string> = {};
  for (const [key, rec] of Object.entries(state.notes)) {
    if (rec.deleted || !rec.text) continue;
    const idx = Number(key);
    if (Number.isInteger(idx) && idx >= 0) out[idx] = rec.text;
  }
  return out;
}

export function withBookmarkToggled(
  state: SyncedStudyState,
  sentenceIndex: number,
  nowSec?: number,
): SyncedStudyState {
  const key = String(sentenceIndex);
  const prev = state.bookmarks[key];
  const updatedAt = nextTimestamp(prev?.updatedAt, nowSec);
  const next: SyncedStudyState = {
    ...state,
    bookmarks: {
      ...state.bookmarks,
      [key]: { present: !(prev?.present ?? false), updatedAt },
    },
    updatedAt: Math.max(state.updatedAt, updatedAt),
  };
  return next;
}

export function withStarredWordToggled(
  state: SyncedStudyState,
  rawWord: string,
  nowSec?: number,
): SyncedStudyState {
  const key = normalizeStudyWord(rawWord) || rawWord.trim().toLowerCase();
  if (!key) return state;
  const prev = state.starredWords[key];
  const updatedAt = nextTimestamp(prev?.updatedAt, nowSec);
  return {
    ...state,
    starredWords: {
      ...state.starredWords,
      [key]: { present: !(prev?.present ?? false), updatedAt },
    },
    updatedAt: Math.max(state.updatedAt, updatedAt),
  };
}

export function withNoteUpdated(
  state: SyncedStudyState,
  sentenceIndex: number,
  text: string,
  nowSec?: number,
): SyncedStudyState {
  const key = String(sentenceIndex);
  const prev = state.notes[key];
  const updatedAt = nextTimestamp(prev?.updatedAt, nowSec);
  const deleted = text.trim().length === 0;
  return {
    ...state,
    notes: {
      ...state.notes,
      [key]: { text: deleted ? "" : text, deleted, updatedAt },
    },
    updatedAt: Math.max(state.updatedAt, updatedAt),
  };
}

export function withProgressUpdated(
  state: SyncedStudyState,
  progress: Omit<StudyProgressRecord, "updatedAt"> & { updatedAt?: number },
  nowSec?: number,
): SyncedStudyState {
  const updatedAt =
    progress.updatedAt ?? nextTimestamp(state.progress?.updatedAt, nowSec);
  const nextProgress: StudyProgressRecord = {
    positionSec: Math.max(0, progress.positionSec),
    durationSec: Math.max(0, progress.durationSec),
    sentenceIndex: Math.max(0, Math.trunc(progress.sentenceIndex)),
    totalSentences: Math.max(0, Math.trunc(progress.totalSentences)),
    updatedAt,
    deviceId: progress.deviceId,
    deviceName: progress.deviceName,
  };
  return {
    ...state,
    progress: nextProgress,
    updatedAt: Math.max(state.updatedAt, updatedAt),
  };
}

const pendingWrites = new Map<string, Promise<void>>();

export async function loadStudyState(
  videoId: string,
  opts?: { baseDataDir?: string; io?: StudyFileIO },
): Promise<SyncedStudyState> {
  if (!videoId) return emptyStudyState("");
  const path = studyFilePath(videoId, opts?.baseDataDir);
  if (!path) return emptyStudyState(videoId);
  const io = opts?.io ?? DEFAULT_IO;
  try {
    if (!(await io.exists(path))) {
      return emptyStudyState(videoId);
    }
    const raw = await io.readFile(path, "utf8");
    const parsed = JSON.parse(raw) as Partial<SyncedStudyState>;
    return normalizeStudyState(parsed, videoId);
  } catch {
    return emptyStudyState(videoId);
  }
}

/**
 * Merges `state` with any existing on-disk `<dataDir>/study/<videoId>.json`
 * before writing so concurrent updates from `ear serve` are never clobbered.
 */
export async function saveStudyState(
  state: SyncedStudyState,
  opts?: { baseDataDir?: string; io?: StudyFileIO },
): Promise<SyncedStudyState> {
  if (!state.videoId) return state;
  const path = studyFilePath(state.videoId, opts?.baseDataDir);
  if (!path) return state;
  const io = opts?.io ?? DEFAULT_IO;

  let result = state;
  const prev = pendingWrites.get(state.videoId) ?? Promise.resolve();
  const next = prev
    .catch(() => {})
    .then(async () => {
      try {
        let merged = normalizeStudyState(state, state.videoId);
        if (await io.exists(path)) {
          try {
            const raw = await io.readFile(path, "utf8");
            const existing = normalizeStudyState(
              JSON.parse(raw) as Partial<SyncedStudyState>,
              state.videoId,
            );
            merged = mergeStudyState(existing, merged);
          } catch {
            // keep incoming normalized state if on-disk file is corrupt
          }
        }
        await io.mkdir(dirname(path), { recursive: true });
        await io.writeFile(path, JSON.stringify(merged, null, 2));
        result = merged;
      } catch {
        // safe no-op when filesystem is unavailable
      }
    });

  pendingWrites.set(state.videoId, next);
  await next;
  if (pendingWrites.get(state.videoId) === next) {
    pendingWrites.delete(state.videoId);
  }
  return result;
}
