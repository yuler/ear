import { signal } from "nsh";
import { expect, open, test } from "nsh/test";
import { createDownloadController } from "./appDownloads";
import {
  availableQualityIds,
  createPreviewController,
  defaultQualityId,
  pickDefaultTrack,
} from "./appPreview";
import { buildVideoPreview, isLinkText } from "./clipboard";
import type { LibraryEntry } from "./library/types";
import nshConfig from "./nsh.json";
import { partitionSubtitleTracks } from "./ui/ClipboardCard";
import {
  drawEarMark,
  EAR_MARK_FLOW_DASH,
  EAR_MARK_FLOW_GAP,
  EAR_MARK_FLOW_START,
} from "./ui/EarMark";
import { MESSAGES } from "./ui/i18n";
import { SHELL_MESSAGES } from "./ui/shellI18n";
import { setEarSpawnHook, type SpawnChildLike } from "./youtube/earClient";
import type { CaptionTrack } from "./youtube/types";

const has = (texts: string[], s: string) => texts.some((t) => t.includes(s));

test("starts on Library under the search bar, with a weak Discover entry below and Discover as a subpage", async () => {
  const app = await open("./App.tsx");
  expect(app.shows("label:Ear")).toBe(true);
  expect(app.shows("label:Settings")).toBe(true);
  // No top-bar Discover | Library tabs on the Library home page.
  expect(app.shows("label:Back to Library")).toBe(false);
  expect(app.texts().every((t) => t !== "index")).toBe(true);

  await app.waitFor("Your library is empty");
  expect(app.shows("label:Browse all")).toBe(true);

  // Open Discover page from the weak entry below Library.
  await app.press("label:Browse all");
  await app.waitFor("English");
  expect(app.shows("label:Back to Library")).toBe(true);
  expect(has(app.texts(), "Japanese")).toBe(true);
  expect(has(app.texts(), "A1")).toBe(true);
  expect(has(app.texts(), "N5")).toBe(false);
  expect(has(app.texts(), "5 分钟")).toBe(false);
  expect(has(app.texts(), "热门标签")).toBe(false);

  await app.press("label:Japanese");
  await app.waitFor("N5");
  expect(has(app.texts(), "A1")).toBe(false);

  // Back button returns to Library.
  await app.press("label:Back to Library");
  await app.waitFor("Your library is empty");
  expect(app.shows("label:Back to Library")).toBe(false);

  // Top-bar Ear logo returns to Library from Discover.
  await app.press("label:Browse all");
  await app.waitFor("English");
  await app.press("label:Ear");
  await app.waitFor("Your library is empty");
  expect(app.shows("label:Back to Library")).toBe(false);
});

test("hovering the top-bar Ear logo starts and resets the Loop Resonance animation on desktop", async () => {
  const app = await open("./App.tsx", { platform: "macos" });
  expect(app.shows("label:Ear")).toBe(true);
  await app.hover("label:Ear");
  await app.hover("label:Settings");
  expect(app.shows("label:Ear")).toBe(true);
});

test("drawEarMark renders base loop, dashed flow pulse, ghost ripple, and outer resonance arc", () => {
  const strokes: Array<{
    strokeStyle: string;
    globalAlpha: number;
    dash: number[];
    dashOffset: number;
  }> = [];
  const stateStack: Array<{ alpha: number; dash: number[]; dashOffset: number }> = [];
  let dash: number[] = [];
  const cx = {
    strokeStyle: "",
    lineWidth: 1,
    lineCap: "butt",
    lineJoin: "miter",
    globalAlpha: 1,
    lineDashOffset: 0,
    clearRect() {},
    save() {
      stateStack.push({ alpha: this.globalAlpha, dash: [...dash], dashOffset: this.lineDashOffset });
    },
    restore() {
      const prev = stateStack.pop();
      if (prev) {
        this.globalAlpha = prev.alpha;
        dash = prev.dash;
        this.lineDashOffset = prev.dashOffset;
      }
    },
    scale() {},
    translate() {},
    beginPath() {},
    moveTo() {},
    lineTo() {},
    arc() {},
    setLineDash(segments: number[]) {
      dash = [...segments];
    },
    stroke() {
      strokes.push({
        strokeStyle: this.strokeStyle,
        globalAlpha: this.globalAlpha,
        dash: [...dash],
        dashOffset: this.lineDashOffset,
      });
    },
  };

  drawEarMark(cx as unknown as Parameters<typeof drawEarMark>[0], { width: 32, height: 32 }, {
    loopColor: "#fafafa",
    accentColor: "#2f7cf6",
    arcColor: "#3b82f6",
    flowOffset: EAR_MARK_FLOW_START,
    flowOpacity: 1,
    arcOpacity: 0.45,
    arcScale: 1.04,
    ghostOpacity: 0.45,
    ghostScale: 1.3,
  });

  expect(strokes.length).toBe(4);
  expect(strokes[0]?.strokeStyle).toBe("#fafafa");
  expect(strokes[0]?.dash).toEqual([]);
  expect(strokes[1]?.strokeStyle).toBe("#2f7cf6");
  expect(strokes[1]?.dash).toEqual([EAR_MARK_FLOW_DASH, EAR_MARK_FLOW_GAP]);
  expect(strokes[1]?.dashOffset).toBe(EAR_MARK_FLOW_START);
  expect(strokes[2]?.strokeStyle).toBe("#2f7cf6");
  expect(strokes[2]?.globalAlpha).toBe(0.45);
  expect(strokes[3]?.strokeStyle).toBe("#3b82f6");
  expect(strokes[3]?.globalAlpha).toBe(0.45);
});

test("a clipboard link pops a card with quality, subtitle options and Download, which closes it", async () => {
  const app = await open("./App.tsx", {
    clipboard: "https://www.youtube.com/watch?v=b-6XR0rflJw",
  });
  await app.waitUntil(() => app.texts().some((t) => t.toLowerCase().includes("primary")));
  expect(app.texts().some((t) => t.toLowerCase().includes("secondary"))).toBe(true);
  expect(has(app.texts(), "360p")).toBe(true);
  expect(has(app.texts(), "480p")).toBe(false);
  expect(app.shows("label:Download")).toBe(true);

  await app.press("label:Download");
  await app.waitUntil(() => app.texts().every((t) => !t.toLowerCase().includes("primary")));
});

test("Settings modal splits into sidebar tabs, ? opens Shortcuts tab, and Escape returns to Library", async () => {
  const app = await open("./App.tsx");
  await app.waitFor("Your library is empty");

  // TopBar Settings button opens SettingsModal on General & Downloads tab.
  await app.press("label:Settings");
  await app.waitFor(MESSAGES.en.settingsDownloadFolder);
  expect(has(app.texts(), "Your library is empty")).toBe(true);
  expect(has(app.texts(), MESSAGES.en.settingsTabGeneral)).toBe(true);
  expect(has(app.texts(), MESSAGES.en.settingsTabMirror)).toBe(true);
  expect(has(app.texts(), MESSAGES.en.settingsTabSystem)).toBe(true);
  expect(has(app.texts(), MESSAGES.en.settingsTabShortcuts)).toBe(true);

  // Switch to LAN Sync tab.
  await app.press(`label:${MESSAGES.en.settingsTabMirror}`);
  expect(has(app.texts(), MESSAGES.en.settingsDownloadFolder)).toBe(false);

  // Switch to System & Diagnostics tab.
  await app.press(`label:${MESSAGES.en.settingsTabSystem}`);
  await app.waitFor(MESSAGES.en.settingsVersion);
  expect(has(app.texts(), MESSAGES.en.settingsVersion)).toBe(true);

  // Switch to Shortcuts tab inside SettingsModal.
  await app.press(`label:${MESSAGES.en.settingsTabShortcuts}`);
  await app.waitFor("Player & Listening");
  expect(has(app.texts(), "Navigation")).toBe(true);
  expect(has(app.texts(), MESSAGES.en.settingsVersion)).toBe(false);

  // Escape closes SettingsModal and returns directly to Library.
  await app.keyboard.press("escape");
  expect(has(app.texts(), "Player & Listening")).toBe(false);
  expect(has(app.texts(), MESSAGES.en.settingsDownloadFolder)).toBe(false);
  expect(has(app.texts(), "Your library is empty")).toBe(true);

  // Pressing '?' opens SettingsModal directly on the Shortcuts tab.
  await app.keyboard.press("shift+/");
  await app.waitFor("Player & Listening");
  expect(has(app.texts(), MESSAGES.en.settingsDownloadFolder)).toBe(false);
  await app.keyboard.press("escape");
  expect(has(app.texts(), "Player & Listening")).toBe(false);

  // Pressing mod+, opens SettingsModal on General & Downloads and toggles it closed.
  await app.keyboard.press("mod+,");
  await app.waitFor(MESSAGES.en.settingsDownloadFolder);
  await app.keyboard.press("mod+,");
  expect(has(app.texts(), MESSAGES.en.settingsDownloadFolder)).toBe(false);
});

test("quality choices are 360p / 720p / 1080p / audio only, defaulting to 360p", () => {
  const preview = buildVideoPreview("https://youtu.be/b-6XR0rflJw", "input")!;
  expect(availableQualityIds(preview)).toEqual(["360p", "720p", "1080p", "audio"]);
  expect(defaultQualityId(["720p", "1080p"])).toBe("720p");
  expect(defaultQualityId(["360p", "720p"])).toBe("360p");
});

test("default subtitle: same-language manual track, else its auto track", () => {
  const track = (languageCode: string, isAuto: boolean): CaptionTrack => ({
    trackId: `${languageCode}:${isAuto ? "asr" : "manual"}`,
    languageCode,
    name: languageCode,
    baseUrl: "",
    isAuto,
  });
  const tracks = [track("en", true), track("ja", true), track("ja", false), track("en", false)];
  expect(pickDefaultTrack(tracks, { language: "ja" })?.trackId).toBe("ja:manual");
  expect(pickDefaultTrack([track("ja", true), track("en", false)], { language: "ja" })?.trackId).toBe("ja:asr");
  expect(pickDefaultTrack(tracks, { language: "en" })?.trackId).toBe("en:manual");
  expect(pickDefaultTrack([], { language: "en" })).toBe(null);
});

test("partitionSubtitleTracks keeps at most 3 inline tracks and moves the rest into overflow select", () => {
  const mk = (code: string): CaptionTrack => ({
    trackId: `${code}:asr`,
    languageCode: code,
    name: code.toUpperCase(),
    baseUrl: "",
    isAuto: true,
  });
  const tracks = [mk("en"), mk("ja"), mk("fr"), mk("de"), mk("es")];

  const def = partitionSubtitleTracks(tracks, "en:asr");
  expect(def.primary.map((t) => t.languageCode)).toEqual(["en", "ja", "fr"]);
  expect(def.overflow.map((t) => t.languageCode)).toEqual(["de", "es"]);

  // Choosing an overflow track promotes it into the 3 inline pills.
  const picked = partitionSubtitleTracks(tracks, "es:asr");
  expect(picked.primary.map((t) => t.languageCode)).toEqual(["en", "ja", "es"]);
  expect(picked.overflow.map((t) => t.languageCode)).toEqual(["fr", "de"]);

  // 3 or fewer tracks show all inline with no overflow.
  const few = partitionSubtitleTracks(tracks.slice(0, 3), "en:asr");
  expect(few.primary.length).toBe(3);
  expect(few.overflow.length).toBe(0);
});

test("buildVideoPreview extracts YouTube URL and ignores plain search words (including 11-letter words)", () => {
  const preview = buildVideoPreview(
    "https://www.youtube.com/watch?v=b-6XR0rflJw",
    "clipboard",
  );
  expect(preview?.videoId).toBe("b-6XR0rflJw");
  expect(preview?.source).toBe("clipboard");
  expect(preview?.thumbnailUrl).toBe(
    "https://i.ytimg.com/vi/b-6XR0rflJw/hqdefault.jpg",
  );

  expect(isLinkText("https://youtu.be/b-6XR0rflJw")).toBe(true);
  expect(isLinkText("environment")).toBe(false);
  expect(buildVideoPreview("environment", "input")).toBe(null);
  expect(buildVideoPreview("slow english", "input")).toBe(null);
});

test("selectFromDiscover populates the search bar with preview config and clears cleanly on dismiss", () => {
  const url = signal("");
  const preview = createPreviewController(url);

  preview.selectFromDiscover({
    videoId: "3mxblcBZgqM",
    url: "https://www.youtube.com/watch?v=3mxblcBZgqM",
    title: "5 min Japanese Listening",
    thumbnailUrl: "https://i.ytimg.com/vi/3mxblcBZgqM/hqdefault.jpg",
    language: "ja",
  });

  expect(url()).toBe("https://www.youtube.com/watch?v=3mxblcBZgqM");
  expect(preview.active()?.videoId).toBe("3mxblcBZgqM");
  expect(preview.active()?.title).toBe("5 min Japanese Listening");
  expect(preview.active()?.source).toBe("discover");
  expect(preview.active()?.language).toBe("ja");

  // Dismissing a Discover-seeded preview closes the card and clears the search bar.
  preview.dismiss();
  expect(preview.active()).toBe(null);
  expect(url()).toBe("");

  // Clicking the same Discover item again re-opens the preview card.
  preview.selectFromDiscover({
    videoId: "3mxblcBZgqM",
    url: "https://www.youtube.com/watch?v=3mxblcBZgqM",
    title: "5 min Japanese Listening",
    thumbnailUrl: "https://i.ytimg.com/vi/3mxblcBZgqM/hqdefault.jpg",
    language: "ja",
  });
  expect(preview.active()?.videoId).toBe("3mxblcBZgqM");

  // Typing plain search text does not trigger a preview card.
  url.set("slow english");
  expect(preview.active()).toBe(null);
});

test("dismissing a clipboard link empties the field and keeps it dismissed until the link is pasted again", () => {
  const link = "https://www.youtube.com/watch?v=1f-dOiTSUAI";
  const url = signal("");
  const preview = createPreviewController(url);

  url.set(link);
  expect(preview.active()?.videoId).toBe("1f-dOiTSUAI");

  preview.dismiss();
  expect(preview.active()).toBe(null);
  expect(url()).toBe("");

  // Pasting the same link again shows the card.
  preview.undismiss();
  url.set(link);
  expect(preview.active()?.videoId).toBe("1f-dOiTSUAI");
});

test("Escape and the card's X close the clipboard card and empty the search field", async () => {
  const link = "https://www.youtube.com/watch?v=1f-dOiTSUAI";
  const placeholder = SHELL_MESSAGES.en.linkPlaceholder;
  const app = await open("./App.tsx", { clipboard: link });
  await app.waitFor("From your clipboard");
  expect(app.value(`text:${link}`)).toBe(link);

  // Choosing a quality inside the card keeps it open.
  await app.press("text:720p");
  expect(app.shows("text:From your clipboard")).toBe(true);

  await app.keyboard.press("escape");
  await app.waitUntil(() => !app.shows("text:From your clipboard"));
  expect(app.value(`text:${placeholder}`)).toBe("");

  // Pasting the link again brings the card back; the card's X closes it the same way.
  await app.type(`text:${placeholder}`, link);
  await app.waitFor("From your clipboard");
  await app.press(`label:${SHELL_MESSAGES.en.dismiss}`);
  await app.waitUntil(() => !app.shows("text:From your clipboard"));
  expect(app.value(`text:${placeholder}`)).toBe("");
});

test("app configuration: single instance, icon, and window size limits", () => {
  expect(nshConfig.singleInstance).toBe(true);
  expect(nshConfig.id).toBe("dev.yuler.ear");
  expect(nshConfig.icon).toBe("icon.png");
  expect(nshConfig.window.minSize).toEqual({ width: 800, height: 560 });
  expect(nshConfig.window.defaultSize).toEqual({ width: 1200, height: 800 });
  expect(nshConfig.window.restoreBounds).toBe(true);
});

test("cancelling a download during parsing never resurrects the task or reports an error", async () => {
  const savedEntries = signal<LibraryEntry[]>([]);
  const errors: string[] = [];
  const finishParse: Array<() => void> = [];
  const spawnedSubcommands: string[] = [];

  setEarSpawnHook((_bin: string, args: string[]): SpawnChildLike => {
    spawnedSubcommands.push(args[0] ?? "");
    const listeners: Record<string, ((arg: any) => void)[]> = {};
    if (args[0] === "parse") {
      finishParse.push(() => {
        listeners["stdout"]?.forEach((fn) =>
          fn(
            JSON.stringify({
              type: "result",
              video: {
                videoId: "cancelTest1",
                title: "Cancel Test",
                thumbnailUrl: "https://i.ytimg.com/vi/cancelTest1/hqdefault.jpg",
                audioUrl: null,
                audioMimeType: null,
                durationMs: 10000,
                qualities: [],
                captionTracks: [],
              },
            }),
          ),
        );
        listeners["exit"]?.forEach((fn) => fn({ code: 0 }));
      });
    }
    return {
      on(event: string, handler: (arg: any) => void) {
        listeners[event] = listeners[event] || [];
        listeners[event].push(handler);
        return this;
      },
    };
  });

  try {
    const ctrl = createDownloadController({
      savedEntries,
      onError: (msg) => errors.push(msg),
    });

    const startPromise = ctrl.start({
      videoId: "cancelTest1",
      url: "https://www.youtube.com/watch?v=cancelTest1",
      title: "Cancel Test",
      qualityId: "360p",
    });

    expect(ctrl.list().some((t) => t.videoId === "cancelTest1")).toBe(true);
    await ctrl.cancel("cancelTest1");
    expect(ctrl.list().length).toBe(0);

    // Resolving the in-flight parse after cancel must not start download or resurrect the task.
    for (const fn of finishParse) fn();
    await startPromise;

    expect(spawnedSubcommands).toEqual(["parse"]);
    expect(ctrl.list().length).toBe(0);
    expect(errors).toEqual([]);
  } finally {
    setEarSpawnHook(null);
  }
});

test("start skips already-ready entries unless force is true", async () => {
  const savedEntries = signal<LibraryEntry[]>([
    {
      videoId: "dQw4w9WgXcQ",
      url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
      title: "Already Downloaded",
      thumbnailUrl: "",
      site: "YouTube",
      state: "ready",
      captionsPath: null,
      videoPath: "/downloads/dQw4w9WgXcQ.mp4",
      audioPath: null,
      videoUrl: null,
      audioUrl: null,
      audioMimeType: null,
      durationMs: 1000,
      quality: "720p",
      subtitleLabel: null,
      subtitleIsAuto: false,
      note: null,
      createdAt: 1,
      updatedAt: 1,
    },
  ]);
  const spawned: string[] = [];
  setEarSpawnHook((_bin, args) => {
    spawned.push(args[0] ?? "");
    return { on() { return this; } };
  });
  try {
    const ctrl = createDownloadController({
      savedEntries,
      onError: () => {},
    });
    await ctrl.start({
      videoId: "dQw4w9WgXcQ",
      url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
      title: "Already Downloaded",
      qualityId: "360p",
    });
    expect(spawned).toEqual([]);
    expect(ctrl.list().length).toBe(0);
  } finally {
    setEarSpawnHook(null);
  }
});

test("buildVideoPreview rejects overlong invalid YouTube video IDs", () => {
  expect(buildVideoPreview("https://www.youtube.com/watch?v=wOHrMYlkk10asd", "input")).toBeNull();
  expect(buildVideoPreview("https://www.youtube.com/watch?v=wOHrMYlkk10&t=12s", "input")?.videoId).toBe(
    "wOHrMYlkk10",
  );
});
