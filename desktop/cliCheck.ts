import { platform, signal } from "nsh";
import { homedir } from "os";
import process from "process";
import { isDevMode } from "./env";
import { showToast } from "./ui/Toast";
import { t } from "./ui/i18n";
import { settings, updateSettings } from "./ui/settings";
import { isNativeHost } from "./youtube/host";

export const EXPECTED_CLI_PROTOCOL = 1;

export type CliState = "checking" | "unavailable" | "missing" | "mismatched" | "current";
export type CliChannel = "standalone" | "bundled" | "dev";
export type CliVersionInfo = {
  version: string;
  channel: CliChannel | null;
  protocol: number | null;
};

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

/**
 * Parses `ear --version` output.
 * Current format: `ear 0.3.0 (standalone; protocol 1)`.
 * Legacy formats (e.g. `ear 0.9.0 (schema v1)` or `ear 0.9.0`) yield `channel: null, protocol: null`.
 */
export function parseCliVersionInfo(stdout: string | undefined): CliVersionInfo | null {
  const text = stdout ?? "";
  const structured = /^ear\s+v?([^\s(]+)\s+\((standalone|bundled|dev);\s*protocol\s+(\d+)\)/m.exec(text);
  if (structured) {
    return {
      version: structured[1],
      channel: structured[2] as CliChannel,
      protocol: Number(structured[3]),
    };
  }
  const legacy = /^ear\s+v?(\S+)/m.exec(text);
  if (legacy) {
    return { version: legacy[1], channel: null, protocol: null };
  }
  return null;
}

/** Extracts just the version token from `ear --version` output. */
export function parseCliVersion(stdout: string | undefined): string | null {
  return parseCliVersionInfo(stdout)?.version ?? null;
}

/**
 * Determines CLI compatibility by comparing `protocol` against the expected protocol.
 * A standalone CLI on PATH with a matching protocol is treated as `current` so Desktop
 * never prompts to overwrite it with the bundled CLI. Legacy output without protocol
 * metadata is treated gracefully as `mismatched`.
 */
export function cliStateFor(
  cli: CliVersionInfo | null,
  expectedProtocol: number = EXPECTED_CLI_PROTOCOL,
): Exclude<CliState, "checking" | "unavailable"> {
  if (cli === null) return "missing";
  if (cli.protocol === null) return "mismatched";
  return cli.protocol === expectedProtocol ? "current" : "mismatched";
}

/** The CLI bundled with this app, per platform. */
export function bundledCliCandidates(os: string = platform.os, home: string | undefined = homeDir()): string[] {
  if (os === "macos") {
    return ["/Applications/Ear.app/Contents/Helpers/ear", ...(home ? [`${home}/Applications/Ear.app/Contents/Helpers/ear`] : [])];
  }
  if (os === "windows") return ["asset:/@ear/ear.exe", "ear.exe"];
  return ["asset:/@ear/ear", ...(home ? [`${home}/.local/share/ear/Ear/ear`] : [])];
}

export async function refreshCliState(): Promise<CliState> {
  const run = runner();
  if (!run) {
    cliState.set("unavailable");
    return "unavailable";
  }
  let info: CliVersionInfo | null = null;
  let found = false;
  for (const bin of ["ear"]) {
    try {
      const res = await run(bin, ["--version"]);
      if (res.code === 0) {
        found = true;
        info = parseCliVersionInfo(res.stdout);
        break;
      }
    } catch {
      // not runnable here; try the next candidate
    }
  }
  const next = found
    ? cliStateFor(info ?? { version: "?", channel: null, protocol: null }, EXPECTED_CLI_PROTOCOL)
    : "missing";
  cliVersion.set(found ? (info?.version ?? null) : null);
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
