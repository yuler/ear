import { describe, expect, test } from "bun:test";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { buildAll, CHROME_PUBLIC_KEY, FIREFOX_ADDON_ID } from "../build";
import {
  aggregateDownloadingPercent,
  captionTrackId,
  extractYouTubeVideoId,
  formatBytes,
  formatDuration,
  formatSpeed,
  formatVersionLabel,
  isWatchOrLiveUrl,
  shortenPath,
  sortDownloads,
  type DownloadState,
} from "../src/shared/protocol";
import { renderInfoFooterHtml, renderTaskListHtml } from "../src/popup/taskList";

describe("YouTube URL detection", () => {
  test("extracts video ID from watch, shorts, and live URLs", () => {
    expect(extractYouTubeVideoId("https://www.youtube.com/watch?v=9bZkp7q19f0")).toBe("9bZkp7q19f0");
    expect(extractYouTubeVideoId("https://m.youtube.com/watch?v=9bZkp7q19f0&t=42s")).toBe("9bZkp7q19f0");
    expect(extractYouTubeVideoId("https://www.youtube.com/shorts/dQw4w9WgXcQ")).toBe("dQw4w9WgXcQ");
    expect(extractYouTubeVideoId("https://www.youtube.com/live/dQw4w9WgXcQ?feature=share")).toBe("dQw4w9WgXcQ");
    expect(extractYouTubeVideoId("https://www.youtube.com/watch?v=wOHrMYlkk10asd")).toBeNull();
    expect(extractYouTubeVideoId("https://www.youtube.com/shorts/wOHrMYlkk10asd")).toBeNull();
    expect(extractYouTubeVideoId("https://www.youtube.com/live/wOHrMYlkk10asd")).toBeNull();
    expect(extractYouTubeVideoId("https://www.youtube.com/")).toBeNull();
    expect(extractYouTubeVideoId("https://example.com/watch?v=9bZkp7q19f0")).toBeNull();
  });

  test("distinguishes watch/live player pages from shorts", () => {
    expect(isWatchOrLiveUrl("https://www.youtube.com/watch?v=9bZkp7q19f0")).toBe(true);
    expect(isWatchOrLiveUrl("https://www.youtube.com/live/9bZkp7q19f0")).toBe(true);
    expect(isWatchOrLiveUrl("https://www.youtube.com/shorts/9bZkp7q19f0")).toBe(false);
    expect(isWatchOrLiveUrl("https://www.youtube.com/results?search_query=ear")).toBe(false);
  });

  test("formats caption track IDs and metrics", () => {
    expect(captionTrackId({ languageCode: "en", name: "English" })).toBe("en:manual");
    expect(captionTrackId({ languageCode: "en", name: "English", kind: "asr" })).toBe("en:asr");
    expect(formatBytes(48 * 1024 * 1024)).toBe("48 MB");
    expect(formatSpeed(5.2 * 1024 * 1024)).toBe("5.2 MB/s");
    expect(formatDuration(868_000)).toBe("14:28");
  });

  test("formats version labels, shortens paths, sorts and aggregates downloads", () => {
    expect(formatVersionLabel("0.0.92")).toBe("v0.0.92");
    expect(formatVersionLabel("v0.0.92")).toBe("v0.0.92");
    expect(formatVersionLabel("0.0.0")).toBe("DEV");
    expect(formatVersionLabel("0.0.92", true)).toBe("DEV");

    expect(shortenPath("/Users/alice/Library/Application Support/dev.yuler.ear/library")).toBe(
      "~/Library/Application Support/dev.yuler.ear/library",
    );
    expect(shortenPath("/home/bob/.local/share/ear/library")).toBe("~/.local/share/ear/library");
    expect(shortenPath("/opt/ear/library")).toBe("/opt/ear/library");

    const mk = (overrides: Partial<DownloadState>): DownloadState => ({
      videoId: "vid1",
      status: "downloading",
      percent: 40,
      speedBps: 1024 * 1024,
      downloadedBytes: 10,
      totalBytes: 100,
      etaSeconds: 12,
      quality: "720p",
      captionTrack: "en:manual",
      ...overrides,
    });

    const list = [
      mk({ videoId: "done1", status: "done", percent: 100, startedAt: 300 }),
      mk({ videoId: "dl1", status: "downloading", percent: 20, startedAt: 100 }),
      mk({ videoId: "dl2", status: "downloading", percent: 80, startedAt: 200 }),
      mk({ videoId: "cur", status: "done", percent: 100, startedAt: 50 }),
    ];

    expect(sortDownloads(list, "cur").map((d) => d.videoId)).toEqual(["cur", "dl2", "dl1", "done1"]);
    expect(aggregateDownloadingPercent(list)).toBe(50);
    expect(aggregateDownloadingPercent([mk({ status: "done", percent: 100 })])).toBeNull();
  });

  test("renders popup task list with current highlight and info footer", () => {
    const downloads: DownloadState[] = [
      {
        videoId: "aaa11111111",
        title: "First Video",
        startedAt: 100,
        status: "downloading",
        percent: 35,
        speedBps: 2 * 1024 * 1024,
        downloadedBytes: 5 * 1024 * 1024,
        totalBytes: 15 * 1024 * 1024,
        etaSeconds: 10,
        quality: "720p",
        captionTrack: "en:manual",
      },
      {
        videoId: "bbb22222222",
        title: "Finished Video",
        startedAt: 200,
        status: "done",
        percent: 100,
        speedBps: 0,
        downloadedBytes: 10 * 1024 * 1024,
        totalBytes: 10 * 1024 * 1024,
        etaSeconds: 0,
        quality: "audio",
        captionTrack: null,
      },
    ];

    const html = renderTaskListHtml(downloads, "bbb22222222", true);
    expect(html).toContain("is-current");
    expect(html).toContain("badge-cur");
    expect(html).toContain("is-clickable");
    expect(html).toContain("clear-finished");
    expect(html.indexOf("Finished Video")).toBeLessThan(html.indexOf("First Video"));

    const footer = renderInfoFooterHtml({
      extVersion: "0.0.92",
      extIsDev: false,
      cliConnected: true,
      cliVersion: "0.0.92",
      cliIsDev: false,
      libraryDir: "/home/yule/.local/share/ear/library",
    });
    expect(footer).toContain("插件 v0.0.92 · CLI v0.0.92");
    expect(footer).toContain("~/.local/share/ear/library");
  });
});

describe("MV3 build output", () => {
  test("builds valid Chrome and Firefox manifests with fixed IDs", async () => {
    await buildAll({ version: "0.0.99", zip: false });
    const dist = join(import.meta.dir, "..", "dist");

    const chromeManifest = JSON.parse(readFileSync(join(dist, "chrome", "manifest.json"), "utf8"));
    expect(chromeManifest.manifest_version).toBe(3);
    expect(chromeManifest.version).toBe("0.0.99");
    expect(chromeManifest.key).toBe(CHROME_PUBLIC_KEY);
    expect(chromeManifest.background.service_worker).toBe("background.js");
    expect(existsSync(join(dist, "chrome", "content.js"))).toBe(true);
    expect(existsSync(join(dist, "chrome", "popup.html"))).toBe(true);
    expect(existsSync(join(dist, "chrome", "icons", "active-128.png"))).toBe(true);

    const ffManifest = JSON.parse(readFileSync(join(dist, "firefox", "manifest.json"), "utf8"));
    expect(ffManifest.manifest_version).toBe(3);
    expect(ffManifest.version).toBe("0.0.99");
    expect(ffManifest.browser_specific_settings.gecko.id).toBe(FIREFOX_ADDON_ID);
    expect(ffManifest.background.scripts).toEqual(["background.js"]);
    expect(ffManifest.key).toBeUndefined();
  });
});
