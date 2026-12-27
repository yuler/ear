import type { EarLocale } from "../store";
import { settings } from "./settings";

/**
 * Copy for the app shell: top bar, link card, Library, Discover and toasts.
 * Kept apart from `i18n.ts` (the player's strings) so each file stays small.
 */
export interface ShellMessages {
  discover: string;
  library: string;
  settings: string;
  groupShort: string;
  groupStatus: string;
  close: string;
  backToLibrary: string;
  linkPlaceholder: string;
  clearLink: string;
  readClipboard: string;
  focusLink: string;
  activeDownloads: (n: number) => string;

  // Link card
  parsing: string;
  parseRetrying: string;
  parseTimedOut: string;
  parseFailed: string;
  parseRetryHint: string;
  quality: string;
  audioOnly: string;
  subtitles: string;
  primarySubtitle: string;
  secondarySubtitle: string;
  subtitlesLabel: (name: string) => string;
  manual: string;
  auto: string;
  translated: string;
  noSubtitles: string;
  secondaryNone: string;
  secondaryHintManual: string;
  secondaryHintTlang: string;
  secondaryHintNone: string;
  moreSubtitles: (n: number) => string;
  fewerSubtitles: string;
  download: string;
  redownload: string;
  alreadyInLibrary: string;
  alreadyDownloading: string;
  returnToPlay: string;
  returnToDownload: string;
  dismiss: string;

  // Library
  libraryEmpty: string;
  libraryEmptyHint: string;
  librarySearchEmpty: (query: string) => string;
  clearSearch: string;
  moreActions: string;
  playItem: string;
  openFolder: string;
  openDownloadFolder: string;
  diskSpaceSummary: (avail: string, total: string) => string;
  copyLink: string;
  linkCopied: string;
  configureDownload: string;
  delete: string;
  deleteTitle: string;
  deleteDescription: (title: string) => string;
  deleteBatchTitle: (n: number) => string;
  deleteBatchDescription: (n: number) => string;
  cancel: string;
  select: string;
  multiSelect: string;
  selectItem: string;
  deselectItem: string;
  done: string;
  selectAll: string;
  deselectAll: string;
  selectedCount: (n: number) => string;
  batchToolbar: string;
  deleteSelected: string;
  exitSelectMode: string;
  autoSubtitles: string;
  noSubtitlesBadge: string;
  audio: string;
  landscapeVideo: string;
  portraitVideo: string;
  downloadingSection: string;
  pause: string;
  resume: string;
  pauseAll: string;
  resumeAll: string;
  retry: string;
  cancelDownload: string;
  stageStarting: string;
  stageMerging: string;
  stagePaused: string;
  stageDone: string;
  stageError: string;

  // Discover
  discoverSectionHint: string;
  browseDiscover: string;
  allLanguages: string;
  english: string;
  japanese: string;
  allLevels: string;
  refresh: string;
  discoverLoading: string;
  discoverFailed: string;
  retryLoad: string;
  discoverEmpty: string;
  resetFilters: string;
  downloaded: string;

  // Toasts
  downloadFailed: string;
  noLocalFile: (title: string) => string;
  openFolderFailed: string;
  revealFileFailed: string;
  secondaryCaptionFailed: string;

  // Device library & subtitle backfill
  localSource: string;
  deviceOnline: string;
  deviceOffline: string;
  deviceOfflineHint: string;
  onlyMissingSubtitles: string;
  backfillMissingSubtitles: (n: number) => string;
  refetchSubtitles: string;
  refetchingSubtitles: string;
  subtitleStatusNone: string;
  subtitleStatusSingle: string;
  subtitleStatusBilingual: string;
  subtitleStatusPendingSync: string;
  deviceEmpty: string;
  deviceEmptyHint: string;
  noMissingSubtitles: string;
  backfillDoneToast: (ok: number) => string;
  backfillPartialToast: (ok: number, failed: number) => string;

  // Study sync & handoff
  handoffPlayingOn: (device: string) => string;
  handoffPausedOn: (device: string) => string;
  handoffContinueHere: string;
  handoffNotInLibrary: string;
  resumedFromDevice: (device: string, time: string) => string;

  // Remote playback control
  remoteControl: string;
  remotePrevSentence: string;
  remoteNextSentence: string;
  remotePlayPause: string;
  remoteABLoop: string;
  remotePushCurrentVideo: string;
  remoteIdle: string;
  remotePushedToast: (device: string) => string;
}

const EN: ShellMessages = {
  discover: "Discover",
  library: "Library",
  settings: "Settings",
  groupShort: "Group",
  groupStatus: "Group Sync Status",
  close: "Close",
  backToLibrary: "Back to Library",
  linkPlaceholder: "Search library or paste a YouTube link",
  clearLink: "Clear search",
  readClipboard: "Read clipboard",
  focusLink: "Search or paste link",
  activeDownloads: (n) => `${n} downloading`,

  parsing: "Reading video…",
  parseRetrying: "Timed out, retrying…",
  parseTimedOut: "Parse timed out (15s)",
  parseFailed: "Couldn't read video info",
  parseRetryHint: "Retry or download with defaults",
  quality: "Quality",
  audioOnly: "Audio only",
  subtitles: "Subtitles",
  primarySubtitle: "Primary",
  secondarySubtitle: "Secondary",
  subtitlesLabel: (name) => `Subtitles: ${name}`,
  manual: "manual",
  auto: "auto",
  translated: "CC",
  noSubtitles: "None",
  secondaryNone: "None",
  secondaryHintManual: "Auto-matched native manual track",
  secondaryHintTlang: "Auto-translated via YouTube",
  secondaryHintNone: "Primary subtitle only",
  moreSubtitles: (n) => `+${n} more`,
  fewerSubtitles: "Less",
  download: "Download",
  redownload: "Re-download",
  alreadyInLibrary: "In library",
  alreadyDownloading: "Downloading",
  returnToPlay: "Return ↵ to play",
  returnToDownload: "Return ↵ to download",
  dismiss: "Dismiss",

  libraryEmpty: "Your library is empty",
  libraryEmptyHint: "Paste a YouTube link above, or pick a curated video below.",
  librarySearchEmpty: (query) => `No items matching “${query}”`,
  clearSearch: "Clear search",
  moreActions: "More actions",
  playItem: "Play",
  openFolder: "Open folder",
  openDownloadFolder: "Open download folder",
  diskSpaceSummary: (avail, total) => `${avail} free / ${total}`,
  copyLink: "Copy link",
  linkCopied: "Link copied",
  configureDownload: "Configure & download",
  delete: "Delete",
  deleteTitle: "Delete this item?",
  deleteDescription: (title) => `“${title}” and its local files will be removed.`,
  deleteBatchTitle: (n) => `Delete ${n} items?`,
  deleteBatchDescription: (n) => `${n} selected items and their local files will be removed.`,
  cancel: "Cancel",
  select: "Select",
  multiSelect: "Multi-select",
  selectItem: "Select",
  deselectItem: "Deselect",
  done: "Done",
  selectAll: "Select all",
  deselectAll: "Deselect all",
  selectedCount: () => "selected",
  batchToolbar: "Batch actions",
  deleteSelected: "Delete selected",
  exitSelectMode: "Exit selection mode",
  autoSubtitles: "Auto subtitles",
  noSubtitlesBadge: "No subtitles",
  audio: "Audio",
  landscapeVideo: "Landscape video",
  portraitVideo: "Portrait video",
  downloadingSection: "Downloading",
  pause: "Pause",
  resume: "Resume",
  pauseAll: "Pause All",
  resumeAll: "Resume All",
  retry: "Retry",
  cancelDownload: "Cancel download",
  stageStarting: "Starting…",
  stageMerging: "Merging…",
  stagePaused: "Paused",
  stageDone: "Complete",
  stageError: "Failed",

  discoverSectionHint: "Curated picks — click to configure & download",
  browseDiscover: "Browse all",
  allLanguages: "All",
  english: "English",
  japanese: "Japanese",
  allLevels: "All levels",
  refresh: "Refresh",
  discoverLoading: "Loading recommendations…",
  discoverFailed: "Couldn't load recommendations",
  retryLoad: "Try again",
  discoverEmpty: "No videos match these filters",
  resetFilters: "Reset filters",
  downloaded: "Downloaded",

  downloadFailed: "Download failed",
  noLocalFile: (title) => `No local file to play: ${title}`,
  openFolderFailed: "Couldn't open folder",
  revealFileFailed: "Couldn't show in file manager",
  secondaryCaptionFailed: "Secondary subtitle couldn't be downloaded; saved primary subtitle only.",

  localSource: "This Mac",
  deviceOnline: "Online",
  deviceOffline: "Offline",
  deviceOfflineHint: "Showing last synced list — subtitles fetched now will sync when reconnected",
  onlyMissingSubtitles: "Missing subtitles",
  backfillMissingSubtitles: (n) => `Fill missing (${n})`,
  refetchSubtitles: "Refetch subtitles",
  refetchingSubtitles: "Fetching subtitles…",
  subtitleStatusNone: "No subtitles",
  subtitleStatusSingle: "Single",
  subtitleStatusBilingual: "Bilingual",
  subtitleStatusPendingSync: "Pending sync",
  deviceEmpty: "No videos reported yet",
  deviceEmptyHint: "Open Ear on your iPhone on the same Wi-Fi to sync its video list.",
  noMissingSubtitles: "All videos already have subtitles",
  backfillDoneToast: (ok) =>
    ok === 1 ? "Subtitles updated" : `Updated subtitles for ${ok} videos`,
  backfillPartialToast: (ok, failed) =>
    `Updated ${ok}, failed ${failed}`,

  handoffPlayingOn: (device) => `Playing on ${device}`,
  handoffPausedOn: (device) => `Paused on ${device}`,
  handoffContinueHere: "Continue here",
  handoffNotInLibrary: "Not downloaded on this device yet",
  resumedFromDevice: (device, time) => `Resumed from ${device} · ${time}`,

  remoteControl: "Remote",
  remotePrevSentence: "Previous sentence",
  remoteNextSentence: "Next sentence",
  remotePlayPause: "Play / Pause",
  remoteABLoop: "A-B Loop",
  remotePushCurrentVideo: "Push current video",
  remoteIdle: "No active video",
  remotePushedToast: (device) => `Pushed video to ${device}`,
};

const ZH: ShellMessages = {
  discover: "发现",
  library: "媒体库",
  settings: "设置",
  groupShort: "群组",
  groupStatus: "群组同步状态",
  close: "关闭",
  backToLibrary: "返回媒体库",
  linkPlaceholder: "搜索媒体库，或粘贴 YouTube 链接",
  clearLink: "清空输入",
  readClipboard: "读取剪贴板",
  focusLink: "搜索或粘贴链接",
  activeDownloads: (n) => `${n} 个下载中`,

  parsing: "正在解析视频…",
  parseRetrying: "解析超时，正在重试…",
  parseTimedOut: "解析超时（15s）",
  parseFailed: "视频信息解析失败",
  parseRetryHint: "可点击重试，或直接按默认配置下载",
  quality: "清晰度",
  audioOnly: "仅音频",
  subtitles: "字幕",
  primarySubtitle: "主字幕",
  secondarySubtitle: "副字幕",
  subtitlesLabel: (name) => `字幕：${name}`,
  manual: "人工",
  auto: "自动",
  translated: "机翻",
  noSubtitles: "无",
  secondaryNone: "不下载",
  secondaryHintManual: "已按母语偏好自动匹配人工轨道",
  secondaryHintTlang: "无母语轨道，自动使用 YouTube 机翻补齐",
  secondaryHintNone: "本次仅下载主字幕（单语模式）",
  moreSubtitles: (n) => `+${n} 更多`,
  fewerSubtitles: "收起",
  download: "下载",
  redownload: "重新下载",
  alreadyInLibrary: "已在媒体库",
  alreadyDownloading: "正在下载中",
  returnToPlay: "按 Return ↵ 播放",
  returnToDownload: "按 Return ↵ 下载",
  dismiss: "关闭",

  libraryEmpty: "媒体库还是空的",
  libraryEmptyHint: "在上方粘贴 YouTube 链接，或从下方精选素材中挑选。",
  librarySearchEmpty: (query) => `没有找到匹配「${query}」的内容`,
  clearSearch: "清空搜索",
  moreActions: "更多操作",
  playItem: "播放",
  openFolder: "打开文件夹",
  openDownloadFolder: "打开下载目录",
  diskSpaceSummary: (avail, total) => `剩余 ${avail} / 共 ${total}`,
  copyLink: "复制链接",
  linkCopied: "已复制链接",
  configureDownload: "配置并下载",
  delete: "删除",
  deleteTitle: "删除这个条目？",
  deleteDescription: (title) => `将移除「${title}」及其本地文件。`,
  deleteBatchTitle: (n) => `删除这 ${n} 个条目？`,
  deleteBatchDescription: (n) => `将移除已选的 ${n} 个条目及其本地文件。`,
  cancel: "取消",
  select: "多选",
  multiSelect: "多选模式",
  selectItem: "选中",
  deselectItem: "取消选中",
  done: "完成",
  selectAll: "全选",
  deselectAll: "取消全选",
  selectedCount: () => "项已选",
  batchToolbar: "批量操作",
  deleteSelected: "删除所选",
  exitSelectMode: "退出多选",
  autoSubtitles: "自动字幕",
  noSubtitlesBadge: "无字幕",
  audio: "音频",
  landscapeVideo: "横屏视频",
  portraitVideo: "竖屏视频",
  downloadingSection: "正在下载",
  pause: "暂停",
  resume: "继续",
  pauseAll: "全部暂停",
  resumeAll: "全部继续",
  retry: "重试",
  cancelDownload: "取消下载",
  stageStarting: "准备中…",
  stageMerging: "合并中…",
  stagePaused: "已暂停",
  stageDone: "下载完成",
  stageError: "下载失败",

  discoverSectionHint: "精选素材，点击预览配置后下载",
  browseDiscover: "查看全部",
  allLanguages: "全部",
  english: "英语",
  japanese: "日语",
  allLevels: "全部等级",
  refresh: "刷新",
  discoverLoading: "正在加载推荐…",
  discoverFailed: "推荐加载失败",
  retryLoad: "重试",
  discoverEmpty: "没有符合筛选条件的视频",
  resetFilters: "重置筛选",
  downloaded: "已下载",

  downloadFailed: "下载失败",
  noLocalFile: (title) => `没有可播放的本地文件：${title}`,
  openFolderFailed: "无法打开文件夹",
  revealFileFailed: "无法在文件管理器中显示",
  secondaryCaptionFailed: "副字幕获取失败，已仅保存主字幕。",

  localSource: "本机",
  deviceOnline: "在线",
  deviceOffline: "离线",
  deviceOfflineHint: "当前展示上次同步清单，现在补抓的字幕会在设备重新连上后自动拉取",
  onlyMissingSubtitles: "仅看缺字幕",
  backfillMissingSubtitles: (n) => `一键补齐 (${n})`,
  refetchSubtitles: "重做字幕",
  refetchingSubtitles: "正在获取字幕…",
  subtitleStatusNone: "无字幕",
  subtitleStatusSingle: "仅单语",
  subtitleStatusBilingual: "双语",
  subtitleStatusPendingSync: "待同步字幕",
  deviceEmpty: "暂未上报视频清单",
  deviceEmptyHint: "在同一局域网下打开 iPhone 端 Ear 即可同步设备上的视频列表。",
  noMissingSubtitles: "当前视频均已补齐字幕",
  backfillDoneToast: (ok) =>
    ok === 1 ? "字幕已更新" : `已更新 ${ok} 个视频的字幕`,
  backfillPartialToast: (ok, failed) =>
    `已更新 ${ok} 个，${failed} 个失败`,

  handoffPlayingOn: (device) => `正在 ${device} 上播放`,
  handoffPausedOn: (device) => `在 ${device} 上暂停`,
  handoffContinueHere: "在此继续",
  handoffNotInLibrary: "本机尚未下载此视频",
  resumedFromDevice: (device, time) => `已从 ${device} 同步进度 · ${time}`,

  remoteControl: "遥控",
  remotePrevSentence: "上一句",
  remoteNextSentence: "下一句",
  remotePlayPause: "播放 / 暂停",
  remoteABLoop: "单句循环",
  remotePushCurrentVideo: "推送当前视频",
  remoteIdle: "当前无播放视频",
  remotePushedToast: (device) => `已推送视频到 ${device}`,
};

export const SHELL_MESSAGES: Record<EarLocale, ShellMessages> = { en: EN, zh: ZH };

/** Shell copy in the current interface language (reactive). */
export function shellT(): ShellMessages {
  return SHELL_MESSAGES[settings().language] ?? EN;
}
