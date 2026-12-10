import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, watch, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import { renderEarIconPng } from "./icons";

// Public SPKI RSA key so every unpacked Chrome install derives the exact same Extension ID:
// lffjnhinhgajghpabghgnjckiepbmgkn (matches cli/src/commands/extension.rs)
const DEFAULT_CHROME_PUBLIC_KEY =
  "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA6FnX1+6YSnd/isMr9s50VnrbrlgXbYJHjc3ByVfBsq9URCgB3VRubtgnE5iJVXvD6KvYBIOUVc3cud5Pf5pwvsYGl5t6m1SKxNOAT3S83OVmHExM0JJ4nqyjwC6isBxvuFkplIlaBOAIedLoG/OwRzoU6c9FN7jhIWrHGG02ZR2GDZWwQCo/oZVN7G92awNzhT2jChonp/HZNo59LA3idKJ0HVfgqNxxs+f717CBaET44bDKY5qVVr3mVoENt3zx/CJmmsg45btK1HNj4yb5cIrdiR2gRoKGsRrvvHyNUyv0SKOeZjM9sLFZfWWiiahnpv5SIKh4nVImRZRxyfIHbQIDAQAB";
const DEFAULT_FIREFOX_ADDON_ID = "ear@yuler.dev";

export const CHROME_PUBLIC_KEY =
  process.env.EAR_CHROME_EXTENSION_KEY?.trim() || DEFAULT_CHROME_PUBLIC_KEY;
export const FIREFOX_ADDON_ID =
  process.env.EAR_FIREFOX_ADDON_ID?.trim() || DEFAULT_FIREFOX_ADDON_ID;

const ROOT = import.meta.dir;
const DIST = join(ROOT, "dist");
const ICON_SIZES = [16, 32, 48, 128];

function parseVersionArg(): string {
  const idx = process.argv.indexOf("--version");
  if (idx >= 0 && process.argv[idx + 1]) {
    return process.argv[idx + 1].replace(/^v/, "");
  }
  return (process.env.EAR_VERSION || "0.0.0").replace(/^v/, "");
}

function writeIcons(outDir: string, isDev: boolean) {
  const iconsDir = join(outDir, "icons");
  mkdirSync(iconsDir, { recursive: true });
  for (const size of ICON_SIZES) {
    writeFileSync(join(iconsDir, `active-${size}.png`), renderEarIconPng(size, true, isDev));
    writeFileSync(join(iconsDir, `muted-${size}.png`), renderEarIconPng(size, false, isDev));
  }
}

async function bundleEntry(entry: string, outFile: string) {
  const result = await Bun.build({
    entrypoints: [resolve(ROOT, entry)],
    target: "browser",
    format: "iife",
    minify: false,
  });
  if (!result.success) {
    const msgs = result.logs.map((l) => l.message).join("\n");
    throw new Error(`Failed bundling ${entry}:\n${msgs}`);
  }
  const text = await result.outputs[0].text();
  writeFileSync(outFile, text);
}

function zipDir(sourceDir: string, outZip: string) {
  if (existsSync(outZip)) rmSync(outZip);
  const res = spawnSync("zip", ["-rq", outZip, "."], { cwd: sourceDir, stdio: "inherit" });
  if (res.status !== 0) {
    throw new Error(`zip failed for ${sourceDir} (exit ${res.status})`);
  }
}

export async function buildAll(options?: { version?: string; zip?: boolean; dev?: boolean }) {
  const version = options?.version ?? parseVersionArg();
  const shouldZip = options?.zip ?? process.argv.includes("--zip");
  const isDev = options?.dev ?? (version === "0.0.0" || process.argv.includes("--dev"));
  const baseManifest = JSON.parse(readFileSync(join(ROOT, "manifest.base.json"), "utf8"));
  const manifestName = isDev ? `${baseManifest.name} (DEV)` : baseManifest.name;

  mkdirSync(DIST, { recursive: true });

  const targets = [
    {
      name: "chrome",
      manifest: {
        ...baseManifest,
        name: manifestName,
        version,
        key: CHROME_PUBLIC_KEY,
        background: { service_worker: "background.js" },
      },
    },
    {
      name: "firefox",
      manifest: {
        ...baseManifest,
        name: manifestName,
        version,
        background: { scripts: ["background.js"] },
        browser_specific_settings: {
          gecko: {
            id: FIREFOX_ADDON_ID,
            strict_min_version: "109.0",
          },
        },
      },
    },
  ];

  // Build JS bundles once into a staging dir, then copy to each browser target
  const stageDir = join(DIST, ".stage");
  rmSync(stageDir, { recursive: true, force: true });
  mkdirSync(stageDir, { recursive: true });

  await Promise.all([
    bundleEntry("src/background/index.ts", join(stageDir, "background.js")),
    bundleEntry("src/content/index.ts", join(stageDir, "content.js")),
    bundleEntry("src/popup/index.ts", join(stageDir, "popup.js")),
  ]);
  cpSync(join(ROOT, "src/popup/index.html"), join(stageDir, "popup.html"));
  writeIcons(stageDir, isDev);

  for (const target of targets) {
    const outDir = join(DIST, target.name);
    rmSync(outDir, { recursive: true, force: true });
    mkdirSync(outDir, { recursive: true });
    cpSync(stageDir, outDir, { recursive: true });
    writeFileSync(join(outDir, "manifest.json"), JSON.stringify(target.manifest, null, 2) + "\n");

    if (shouldZip) {
      zipDir(outDir, join(DIST, `ear-extension-${target.name}.zip`));
    }
  }

  rmSync(stageDir, { recursive: true, force: true });
  console.log(`Built Ear extension v${version}${isDev ? " [DEV]" : ""} → dist/chrome & dist/firefox${shouldZip ? " (+ zips)" : ""}`);
}

if (import.meta.main) {
  await buildAll();
  if (process.argv.includes("--watch")) {
    let timer: ReturnType<typeof setTimeout> | null = null;
    const scheduleRebuild = (filename?: string | null) => {
      if (timer) clearTimeout(timer);
      timer = setTimeout(async () => {
        console.log(`[extension:watch] Rebuilding (${filename || "change"})…`);
        try {
          await buildAll();
        } catch (err) {
          console.error("[extension:watch] Build failed:", err);
        }
      }, 120);
    };
    for (const target of [join(ROOT, "src"), join(ROOT, "icons.ts"), join(ROOT, "manifest.base.json")]) {
      watch(target, { recursive: target.endsWith("src") }, (_event, filename) => {
        scheduleRebuild(filename);
      });
    }
    console.log("[extension:watch] Watching extension/src, icons.ts, manifest.base.json (Ctrl+C to stop)");
  }
}
