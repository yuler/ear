import { expect, test } from "nsh/test";
import {
  earBinaryCandidates,
  earDownload,
  earParse,
  EarParseTimeoutError,
  earProbe,
  earStorage,
  resolveEarLibraryDir,
  setEarBinaryCandidates,
  setEarSpawnHook,
} from "./earClient";
import { buildVideoPreview, fetchVideoPreviewMeta } from "../clipboard";

test("resolveEarLibraryDir isolates Dev under <dataDir>/dev/library and preserves overrides", () => {
  expect(resolveEarLibraryDir("/tmp/ear-prod", {})).toBe(
    "/tmp/ear-prod/dev/library",
  );

  expect(
    resolveEarLibraryDir("/tmp/ear-prod", {
      EAR_DATA_DIR: "/tmp/ear-override",
    }),
  ).toBe("/tmp/ear-override/library");

  expect(
    resolveEarLibraryDir("/tmp/ear-prod", {
      EAR_ENV: "prod",
    }),
  ).toBe("/tmp/ear-prod/library");

  expect(resolveEarLibraryDir(undefined, {})).toBe(null);
});

test("earDownload passes --library-dir in argv to isolate CLI writes", async () => {
  let capturedBin = "";
  let capturedArgs: string[] = [];

  setEarBinaryCandidates(["./ear"]);
  setEarSpawnHook((bin, args) => {
    capturedBin = bin;
    capturedArgs = args;
    const handlers: Record<string, (arg: any) => void> = {};
    setTimeout(() => {
      handlers.stdout?.(
        JSON.stringify({
          type: "result",
          path: "/tmp/out.mp4",
          sizeBytes: 1234,
        }),
      );
      handlers.exit?.({ code: 0 });
    }, 0);
    return {
      on(event: string, handler: (arg: any) => void) {
        handlers[event] = handler;
      },
    };
  });

  try {
    const res = await earDownload({
      videoId: "abc123",
      qualityId: "720p",
      outputPath: "/tmp/out.mp4",
      libraryDir: "/tmp/ear-prod/dev/library",
    });
    expect(capturedBin).toBe("./ear");
    expect(capturedArgs).toContain("download");
    expect(capturedArgs).toContain("abc123");
    expect(capturedArgs).toContain("--json");
    expect(capturedArgs).not.toContain("--video-id");
    expect(capturedArgs).toContain("--no-library-sync");
    expect(capturedArgs).toContain("--no-captions");
    const libFlagIdx = capturedArgs.indexOf("--library-dir");
    expect(libFlagIdx).toBeGreaterThan(-1);
    expect(capturedArgs[libFlagIdx + 1]).toBe("/tmp/ear-prod/dev/library");
    expect(res).toEqual({ path: "/tmp/out.mp4", sizeBytes: 1234 });
  } finally {
    setEarSpawnHook(null);
    setEarBinaryCandidates(null);
  }
});

test("earDownload preserves Dev argv isolation while stopping on application errors", async () => {
  const calls: string[][] = [];
  setEarBinaryCandidates(["ear-primary", "ear-fallback"]);
  setEarSpawnHook((_bin, args) => {
    calls.push([...args]);
    const handlers: Record<string, (arg: any) => void> = {};
    setTimeout(() => {
      handlers.stdout?.(JSON.stringify({ type: "error", message: "Download rejected" }));
      handlers.exit?.({ code: 1 });
    }, 0);
    return {
      on(event: string, handler: (arg: any) => void) {
        handlers[event] = handler;
      },
    };
  });

  try {
    let error: Error | null = null;
    try {
      await earDownload({
        videoId: "abc123",
        qualityId: "720p",
        outputPath: "/tmp/ear-prod/dev/library/out.mp4",
        libraryDir: resolveEarLibraryDir("/tmp/ear-prod", {}),
      });
    } catch (e) {
      error = e as Error;
    }
    expect(error?.name).toBe("EarApplicationError");
    expect(error?.message).toBe("Download rejected");
    expect(calls.length).toBe(1);
    const args = calls[0]!;
    expect(args.indexOf("--library-dir")).toBeGreaterThan(-1);
    expect(args[args.indexOf("--library-dir") + 1]).toBe("/tmp/ear-prod/dev/library");
  } finally {
    setEarSpawnHook(null);
    setEarBinaryCandidates(null);
  }
});

test("earDownload supports overriding noLibrarySync and noCaptions flags", async () => {
  let capturedArgs: string[] = [];
  setEarBinaryCandidates(["./ear"]);
  setEarSpawnHook((_bin, args) => {
    capturedArgs = args;
    const handlers: Record<string, (arg: any) => void> = {};
    setTimeout(() => {
      handlers.stdout?.(
        JSON.stringify({
          type: "result",
          path: "/tmp/out.mp4",
          sizeBytes: 999,
        }),
      );
      handlers.exit?.({ code: 0 });
    }, 0);
    return {
      on(event: string, handler: (arg: any) => void) {
        handlers[event] = handler;
      },
    };
  });

  try {
    await earDownload({
      videoId: "abc123",
      qualityId: "720p",
      outputPath: "/tmp/out.mp4",
      noLibrarySync: false,
      noCaptions: false,
    });
    expect(capturedArgs).not.toContain("--no-library-sync");
    expect(capturedArgs).not.toContain("--no-captions");
  } finally {
    setEarSpawnHook(null);
    setEarBinaryCandidates(null);
  }
});

test("earBinaryCandidates includes macOS app bundle Helpers/ear paths on macos only", () => {
  const macCandidates = earBinaryCandidates("macos", "/Users/alice");
  expect(macCandidates).toContain("ear");
  expect(macCandidates).toContain("/Applications/Ear.app/Contents/Helpers/ear");
  expect(macCandidates).toContain("/Users/alice/Applications/Ear.app/Contents/Helpers/ear");
  expect(macCandidates).toContain("/Users/alice/.local/bin/ear");
  expect(macCandidates.indexOf("ear")).toBeLessThan(
    macCandidates.indexOf("/Applications/Ear.app/Contents/Helpers/ear"),
  );

  const linuxCandidates = earBinaryCandidates("linux", "/home/alice");
  expect(linuxCandidates).toContain("ear");
  expect(linuxCandidates).toContain("asset:/@ear/ear");
  expect(linuxCandidates).toContain("/home/alice/.local/bin/ear");
  expect(linuxCandidates).not.toContain("/Applications/Ear.app/Contents/Helpers/ear");

  const winCandidates = earBinaryCandidates("windows", "C:\\Users\\alice");
  expect(winCandidates).toContain("asset:/@ear/ear.exe");
  expect(winCandidates).toContain("ear.exe");
});

test("earStorage parses storage JSON output from ear CLI", async () => {
  let capturedArgs: string[] = [];
  setEarBinaryCandidates(["./ear"]);
  setEarSpawnHook((_bin, args) => {
    capturedArgs = args;
    const handlers: Record<string, (arg: any) => void> = {};
    setTimeout(() => {
      handlers.stdout?.(
        JSON.stringify({
          v: 1,
          type: "storage",
          path: "/home/alice/Downloads",
          availableBytes: 120 * 1024 ** 3,
          totalBytes: 500 * 1024 ** 3,
        }),
      );
      handlers.exit?.({ code: 0 });
    }, 0);
    return {
      on(event: string, handler: (arg: any) => void) {
        handlers[event] = handler;
      },
    };
  });

  try {
    const info = await earStorage("/home/alice/Downloads");
    expect(capturedArgs).toEqual(["storage", "/home/alice/Downloads", "--json"]);
    expect(info).toEqual({
      path: "/home/alice/Downloads",
      availableBytes: 120 * 1024 ** 3,
      totalBytes: 500 * 1024 ** 3,
    });
  } finally {
    setEarSpawnHook(null);
    setEarBinaryCandidates(null);
  }
});

test("earProbe parses batch video dimension results from ear CLI", async () => {
  let capturedArgs: string[] = [];
  setEarBinaryCandidates(["./ear"]);
  setEarSpawnHook((_bin, args) => {
    capturedArgs = args;
    const handlers: Record<string, (arg: any) => void> = {};
    setTimeout(() => {
      handlers.stdout?.(
        JSON.stringify({
          v: 1,
          type: "probe",
          results: [
            { path: "/downloads/p.mp4", width: 720, height: 1280 },
            { path: "/downloads/l.mp4", width: 1920, height: 1080 },
            { path: "/downloads/bad.mp4", width: null, height: null },
          ],
        }),
      );
      handlers.exit?.({ code: 0 });
    }, 0);
    return {
      on(event: string, handler: (arg: any) => void) {
        handlers[event] = handler;
      },
    };
  });

  try {
    const dims = await earProbe(["/downloads/p.mp4", "/downloads/l.mp4", "/downloads/bad.mp4"]);
    expect(capturedArgs).toEqual([
      "probe",
      "/downloads/p.mp4",
      "/downloads/l.mp4",
      "/downloads/bad.mp4",
      "--json",
    ]);
    expect(dims).toEqual({
      "/downloads/p.mp4": { width: 720, height: 1280 },
      "/downloads/l.mp4": { width: 1920, height: 1080 },
    });
  } finally {
    setEarSpawnHook(null);
    setEarBinaryCandidates(null);
  }
});

test("earParse rejects with EarParseTimeoutError and stops trying other candidates", async () => {
  let spawnCount = 0;
  let killed = false;
  setEarBinaryCandidates(["./ear-1", "./ear-2"]);
  setEarSpawnHook(() => {
    spawnCount++;
    return {
      on() {},
      kill() {
        killed = true;
      },
    } as any;
  });

  try {
    let caught: unknown = null;
    try {
      await earParse("https://www.youtube.com/watch?v=abc12345678", undefined, {
        timeoutMs: 25,
      });
    } catch (err) {
      caught = err;
    }
    expect(caught instanceof EarParseTimeoutError).toBe(true);
    expect(spawnCount).toBe(1);
    expect(killed).toBe(true);
  } finally {
    setEarSpawnHook(null);
    setEarBinaryCandidates(null);
  }
});

test("fetchVideoPreviewMeta auto-retries once on timeout and reports parseError when all attempts fail", async () => {
  let attempts = 0;
  const messages: string[] = [];
  setEarBinaryCandidates(["./ear"]);
  setEarSpawnHook(() => {
    attempts++;
    return { on() {} };
  });

  try {
    const base = buildVideoPreview(
      "https://www.youtube.com/watch?v=abc12345678",
      "input",
    )!;
    const res = await fetchVideoPreviewMeta(
      base,
      undefined,
      (ev) => {
        if (ev.message) messages.push(ev.message);
      },
      { timeoutMs: 20, maxRetries: 1 },
    );
    expect(attempts).toBe(2);
    expect(messages).toContain("retrying…");
    expect(res.isParsed).toBe(true);
    expect(res.parseTimedOut).toBe(true);
    expect(Boolean(res.parseError)).toBe(true);
  } finally {
    setEarSpawnHook(null);
    setEarBinaryCandidates(null);
  }
});
