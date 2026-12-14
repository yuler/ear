/** Entry lifecycle: downloading in progress, paused, ready to practice, or failed. */
export type LibraryEntryState =
  | "pending"
  | "downloading"
  | "paused"
  | "ready"
  | "error";

/** Client that initiated the download (for lock & UI attribution). */
export type DownloadSource = "desktop" | "extension" | "cli";

export type DownloadStage =
  | "starting"
  | "downloading"
  | "paused"
  | "merging"
  | "done"
  | "error";

export type DownloadTaskProgress = {
  videoId: string;
  title: string;
  thumbnailUrl: string;
  qualityLabel: string;
  subtitleLabel: string;
  subtitleIsAuto: boolean;
  targetPath: string;
  stage: DownloadStage;
  percent: number;
  downloadedBytes: number;
  totalBytes: number;
  speedBps: number;
  etaSeconds: number | null;
  source?: DownloadSource | string | null;
  error?: string | null;
};

/**
 * One library record — Downbit-style per-task metadata.
 * Stored at `dataDir/library/<videoId>.json`.
 */
export type LibraryEntry = {
  videoId: string;
  url: string;
  title: string;
  /** Video poster / thumbnail URL (defaults to YouTube hqdefault.jpg). */
  thumbnailUrl?: string | null;
  /** Absolute path to locally cached poster image (`library/<videoId>/poster.jpg`), or null. */
  posterPath?: string | null;
  site: "YouTube" | "SoundCloud" | string;
  state: LibraryEntryState;
  /** Absolute path to captions JSON, or null. */
  captionsPath: string | null;
  /** Absolute path to optional secondary captions JSON, or null. */
  secondaryCaptionsPath?: string | null;
  /** Absolute path to local video, or null. */
  videoPath: string | null;
  /** Absolute path to local audio, or null. */
  audioPath: string | null;
  /** Remote video URL for streaming when videoPath is null. */
  videoUrl: string | null;
  /** Remote audio URL for streaming when audioPath is null. */
  audioUrl: string | null;
  audioMimeType: string | null;
  durationMs: number | null;
  /** Natural video display width in pixels (null for audio-only or unknown). */
  videoWidth?: number | null;
  /** Natural video display height in pixels (null for audio-only or unknown). */
  videoHeight?: number | null;
  /** Selected quality label (e.g. "720p", "1080p", "Audio (M4A)"). */
  quality?: string | null;
  /** Selected subtitle summary (e.g. "English · 人工", "English · CC 机翻"). */
  subtitleLabel?: string | null;
  /** Whether the selected subtitle track is auto-generated CC. */
  subtitleIsAuto?: boolean | null;
  /** Selected secondary subtitle summary (e.g. "简体中文 · 人工", "简体中文 · CC 机翻"). */
  secondarySubtitleLabel?: string | null;
  /** Whether the secondary subtitle track is auto-generated / machine-translated. */
  secondarySubtitleIsAuto?: boolean | null;
  /** Downloaded media file size in bytes. */
  sizeBytes?: number | null;
  /** Dynamically downloaded bytes so far. */
  downloadedBytes?: number | null;
  /** Download percentage (0.0 - 100.0). */
  percent?: number | null;
  /** Current speed in bytes per second. */
  speedBps?: number | null;
  /** Estimated time remaining in seconds. */
  etaSeconds?: number | null;
  /** Why media was not saved, or parse/download error detail. */
  note: string | null;
  /** Client that initiated this download (e.g. "desktop", "extension", "cli"). */
  source?: DownloadSource | string | null;
  createdAt: number;
  updatedAt: number;
};

/** One line in `archive.jsonl` — dedup index, not full history. */
export type ArchiveRecord = {
  k: ["youtube", string];
  p: string | null;
  captions: string | null;
};
