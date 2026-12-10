import { describe, expect, test } from "bun:test";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { buildAll, CHROME_PUBLIC_KEY, FIREFOX_ADDON_ID } from "../build";
import {
  captionTrackId,
  extractYouTubeVideoId,
  formatBytes,
  formatDuration,
  formatSpeed,
  isWatchOrLiveUrl,
} from "../src/shared/protocol";

describe("YouTube URL detection", () => {
  test("extracts video ID from watch, shorts, and live URLs", () => {
    expect(extractYouTubeVideoId("https://www.youtube.com/watch?v=9bZkp7q19f0")).toBe("9bZkp7q19f0");
    expect(extractYouTubeVideoId("https://m.youtube.com/watch?v=9bZkp7q19f0&t=42s")).toBe("9bZkp7q19f0");
    expect(extractYouTubeVideoId("https://www.youtube.com/shorts/dQw4w9WgXcQ")).toBe("dQw4w9WgXcQ");
    expect(extractYouTubeVideoId("https://www.youtube.com/live/dQw4w9WgXcQ?feature=share")).toBe("dQw4w9WgXcQ");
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
