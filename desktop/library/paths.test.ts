import { expect, test } from "nsh/test";
import {
  openDirectoryOrToast,
  openSystemPath,
  revealInFileManager,
  revealInFileManagerOrToast,
} from "./paths";

type Proc = {
  platform: string;
  run?: (cmd: string, args: string[]) => Promise<{ code: number }>;
};

async function withProcess(
  platform: string,
  run: (cmd: string, args: string[]) => Promise<{ code: number }>,
  fn: () => Promise<void>,
): Promise<Array<{ cmd: string; args: string[] }>> {
  const proc = process as unknown as Proc;
  const platformDesc = Object.getOwnPropertyDescriptor(proc, "platform");
  const originalRun = proc.run;
  const calls: Array<{ cmd: string; args: string[] }> = [];

  try {
    Object.defineProperty(proc, "platform", {
      value: platform,
      configurable: true,
    });
    proc.run = async (cmd: string, args: string[]) => {
      calls.push({ cmd, args });
      return run(cmd, args);
    };
    await fn();
  } finally {
    if (platformDesc) Object.defineProperty(proc, "platform", platformDesc);
    proc.run = originalRun;
  }
  return calls;
}

test("openSystemPath on macOS uses open and never calls ear", async () => {
  const calls = await withProcess(
    "macos",
    async () => ({ code: 0 }),
    async () => {
      expect(await openSystemPath("/tmp/ear-open-dir")).toBe(true);
    },
  );
  expect(calls).toEqual([{ cmd: "open", args: ["/tmp/ear-open-dir"] }]);
  expect(calls.some((c) => c.cmd === "ear")).toBe(false);
});

test("revealInFileManager on macOS uses open -R and never calls ear", async () => {
  const calls = await withProcess(
    "macos",
    async () => ({ code: 0 }),
    async () => {
      expect(await revealInFileManager("/tmp/ear-open-file.mp4")).toBe(true);
    },
  );
  expect(calls).toEqual([
    { cmd: "open", args: ["-R", "/tmp/ear-open-file.mp4"] },
  ]);
  expect(calls.some((c) => c.cmd === "ear")).toBe(false);
});

test("openSystemPath on Windows uses explorer and never calls ear", async () => {
  const calls = await withProcess(
    "windows",
    async () => ({ code: 0 }),
    async () => {
      expect(await openSystemPath("C:/Users/me/Downloads")).toBe(true);
    },
  );
  expect(calls).toEqual([
    { cmd: "explorer", args: ["C:\\Users\\me\\Downloads"] },
  ]);
  expect(calls.some((c) => c.cmd === "ear")).toBe(false);
});

test("openDirectoryOrToast notifies on failure and not on success", async () => {
  const notes: Array<{ message: string; kind?: string }> = [];
  const notify = (message: string, kind?: string) => {
    notes.push({ message, kind });
  };

  await withProcess(
    "macos",
    async () => ({ code: 0 }),
    async () => {
      expect(await openDirectoryOrToast("/tmp/ear-open-ok", notify)).toBe(true);
    },
  );
  expect(notes).toEqual([]);

  await withProcess(
    "macos",
    async () => ({ code: 1 }),
    async () => {
      expect(await openDirectoryOrToast("/tmp/ear-open-fail", notify)).toBe(
        false,
      );
    },
  );
  expect(notes.length).toBe(1);
  expect(notes[0]?.kind).toBe("error");
  expect(notes[0]?.message.length).toBeGreaterThan(0);
});

test("revealInFileManagerOrToast notifies on failure", async () => {
  const notes: Array<{ message: string; kind?: string }> = [];
  const notify = (message: string, kind?: string) => {
    notes.push({ message, kind });
  };

  await withProcess(
    "macos",
    async () => ({ code: 1 }),
    async () => {
      expect(
        await revealInFileManagerOrToast("/tmp/missing/file.mp4", notify),
      ).toBe(false);
    },
  );
  expect(notes.length).toBe(1);
  expect(notes[0]?.kind).toBe("error");
});
