import { platform, signal } from "nsh";
import { homedir } from "os";
import process from "process";
import { isDevMode } from "./env";
import { showToast } from "./ui/Toast";
import { t } from "./ui/i18n";
import { settings, updateSettings } from "./ui/settings";
import { CURRENT_APP_VERSION } from "./updater";
import { isNativeHost } from "./youtube/host";

export type CliState = "checking" | "unavailable" | "missing" | "mismatched" | "current";

export type CliRunResult = { code?: number | null; stdout?: string };
export type CliRunner = (bin: string, args: string[]) => Promise<CliRunResult>;

export const cliState = signal<CliState>("checking");
/** Version printed by the `ear` on PATH; null when missing. */
export const cliVersion = signal<string | null>(null);
export const cliInstalling = signal(false);
/** The prompt was closed with "Later" during this session. */
export const cliPromptHidden = signal(false);
/** Dev builds report 0.0.0, so they would always look mismatched; no prompt there. */
export const cliPromptDevSuppressed = signal(isDevMode());

let runnerOverride: CliRunner | null = null;

/** Test seam: replace process execution. Pass null to restore the host. */
export function setCliRunner(runner: CliRunner | null): void {
  runnerOverride = runner;
}

const hostRunner: CliRunner = (bin, args) => process.run(bin, args, { timeoutMs: 30_000 });

function runner(): CliRunner | null {
  if (runnerOverride) return runnerOverride;
  if (isNativeHost() && typeof process.run === "function") return hostRunner;
  return null;
}

function homeDir(): string | undefined {
  try {
    return homedir();
  } catch {
    return undefined;
  }
}

/** "ear 0.9.0 (schema v1)" and "ear 0.9.0 [DEV] (schema v1)" both give "0.9.0". */
export function parseCliVersion(stdout: string | undefined): string | null {
  const m = /^ear\s+v?(\S+)/m.exec(stdout ?? "");
  return m ? m[1] : null;
}

export function cliStateFor(cli: string | null, app: string): Exclude<CliState, "checking" | "unavailable"> {
  if (cli === null) return "missing";
  return cli === app.replace(/^v/, "") ? "current" : "mismatched";
}

/** The CLI bundled with this app, per platform. */
export function bundledCliCandidates(os: string = platform.os, home: string | undefined = homeDir()): string[] {
  if (os === "macos") {
    return ["/Applications/Ear.app/Contents/Helpers/ear", ...(home ? [`${home}/Applications/Ear.app/Contents/Helpers/ear`] : [])];
  }
  // Bundle layout: Ear.exe next to bin\ear.exe (same name would collide on Windows). The relative path is
  // only a guess at the app dir; "ear.exe" works through PATH once install.ps1 or install-cli has run.
  if (os === "windows") return ["bin\\ear.exe", "ear.exe"];
  return home ? [`${home}/.local/share/ear/Ear/ear`] : [];
}

export async function refreshCliState(): Promise<CliState> {
  const run = runner();
  if (!run) {
    cliState.set("unavailable");
    return "unavailable";
  }
  let version: string | null = null;
  let found = false;
  for (const bin of ["ear"]) {
    try {
      const res = await run(bin, ["--version"]);
      if (res.code === 0) {
        found = true;
        version = parseCliVersion(res.stdout);
        break;
      }
    } catch {
      // not runnable here; try the next candidate
    }
  }
  const next = found ? cliStateFor(version ?? "?", CURRENT_APP_VERSION) : "missing";
  cliVersion.set(found ? version : null);
  cliState.set(next);
  return next;
}

/** Runs the bundled `ear install-cli`, then re-checks. Resolves true when the CLI is current. */
export async function installCli(): Promise<boolean> {
  const run = runner();
  if (!run || cliInstalling()) return false;
  cliInstalling.set(true);
  try {
    for (const bin of bundledCliCandidates()) {
      try {
        const res = await run(bin, ["install-cli"]);
        if (res.code === 0) break;
      } catch {
        // bundled binary not at this location; try the next
      }
    }
    const state = await refreshCliState();
    if (state !== "current") showToast(t(settings().language).cliInstallFailed, "error");
    return state === "current";
  } finally {
    cliInstalling.set(false);
  }
}

export function cliPromptOpen(): boolean {
  const s = cliState();
  return (
    (s === "missing" || s === "mismatched") &&
    !settings().cliReminderDismissed &&
    !cliPromptHidden() &&
    !cliPromptDevSuppressed()
  );
}

export function dismissCliPromptForever(): void {
  updateSettings({ cliReminderDismissed: true });
}
