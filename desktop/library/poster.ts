import { exists, mkdir, stat, unlink, writeFile } from "fs/promises";
import process from "process";
import { isNativeHost } from "../youtube/host";
import { entryDir, posterFile } from "./paths";
import type { LibraryEntry } from "./types";

const MAX_POSTER_BYTES = 5 * 1024 * 1024;

function ffmpegCandidates(): string[] {
  if (process.platform === "macos") {
    return ["ffmpeg", "/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"];
  }
  return ["ffmpeg"];
}

async function isNonEmptyFile(path: string): Promise<boolean> {
  try {
    if (!(await exists(path))) return false;
    const info = await stat(path);
    return info.size > 0;
  } catch {
    return false;
  }
}

async function downloadPosterToFile(
  thumbnailUrl: string,
  targetPath: string,
  fetchImpl: typeof fetch,
): Promise<boolean> {
  const trimmed = thumbnailUrl.trim();
  if (!trimmed || !/^https?:\/\//i.test(trimmed)) return false;
  try {
    const res = await fetchImpl(trimmed);
    if (!res.ok) return false;
    const buf = new Uint8Array(await res.arrayBuffer());
    if (buf.byteLength === 0 || buf.byteLength > MAX_POSTER_BYTES) return false;
    await writeFile(targetPath, buf);
    return await isNonEmptyFile(targetPath);
  } catch {
    return false;
  }
}

async function extractPosterWithFfmpeg(
  videoPath: string,
  targetPath: string,
): Promise<boolean> {
  if (!isNativeHost() || typeof process.run !== "function") return false;
  if (!(await isNonEmptyFile(videoPath))) return false;

  for (const bin of ffmpegCandidates()) {
    for (const seek of ["1", "0"]) {
      try {
        const res = await process.run(
          bin,
          [
            "-y",
            "-loglevel",
            "error",
            "-ss",
            seek,
            "-i",
            videoPath,
            "-frames:v",
            "1",
            "-q:v",
            "3",
            targetPath,
          ],
          { timeoutMs: 15_000 },
        );
        if (res.code === 0 && (await isNonEmptyFile(targetPath))) {
          return true;
        }
      } catch {
        // try next seek or binary
      }
    }
  }
  await unlink(targetPath).catch(() => {});
  return false;
}

export type EnsurePosterOptions = {
  videoId: string;
  thumbnailUrl?: string | null;
  videoPath?: string | null;
  fetchImpl?: typeof fetch;
};

/**
 * Ensure `library/<videoId>/poster.jpg` exists on disk.
 * 1. Reuse existing non-empty poster file.
 * 2. Fetch remote `thumbnailUrl` and save locally.
 * 3. Fall back to extracting an early frame from `videoPath` via ffmpeg.
 */
export async function ensureLocalPoster(
  opts: EnsurePosterOptions,
): Promise<string | null> {
  if (!opts.videoId) return null;
  const target = posterFile(opts.videoId);
  if (await isNonEmptyFile(target)) {
    return target;
  }
  try {
    await mkdir(entryDir(opts.videoId), { recursive: true });
  } catch {
    return null;
  }

  const fetchImpl = opts.fetchImpl ?? globalThis.fetch;
  if (opts.thumbnailUrl && typeof fetchImpl === "function") {
    const downloaded = await downloadPosterToFile(
      opts.thumbnailUrl,
      target,
      fetchImpl,
    );
    if (downloaded) return target;
  }

  if (opts.videoPath) {
    const extracted = await extractPosterWithFfmpeg(opts.videoPath, target);
    if (extracted) return target;
  }

  return null;
}

/**
 * Lazily backfill missing local posters for ready entries.
 * Calls `onUpdated` for each entry that gains a local `posterPath`.
 */
export async function backfillMissingPosters(
  entries: LibraryEntry[],
  onUpdated: (updated: LibraryEntry) => Promise<void> | void,
  fetchImpl?: typeof fetch,
): Promise<void> {
  for (const entry of entries) {
    if (entry.state !== "ready") continue;
    if (entry.posterPath && (await isNonEmptyFile(entry.posterPath))) {
      continue;
    }
    const posterPath = await ensureLocalPoster({
      videoId: entry.videoId,
      thumbnailUrl: entry.thumbnailUrl,
      videoPath: entry.videoPath,
      fetchImpl,
    });
    if (posterPath) {
      await onUpdated({ ...entry, posterPath });
    }
  }
}
