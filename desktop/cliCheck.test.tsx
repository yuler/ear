import { expect, open, test } from "nsh/test";
import {
  bundledCliCandidates,
  cliStateFor,
  EXPECTED_CLI_PROTOCOL,
  parseCliVersion,
  parseCliVersionInfo,
} from "./cliCheck";
import { normalizeSettings } from "./store";
import { MESSAGES } from "./ui/i18n";

const m = MESSAGES.en;
const has = (texts: string[], s: string) => texts.some((t) => t.includes(s));

test("parseCliVersionInfo reads structured and legacy output; cliStateFor compares protocol", () => {
  expect(parseCliVersionInfo("ear 0.3.0 (standalone; protocol 1)\n")).toEqual({
    version: "0.3.0",
    channel: "standalone",
    protocol: 1,
  });
  expect(parseCliVersionInfo("ear 0.1.0 (bundled; protocol 2)")).toEqual({
    version: "0.1.0",
    channel: "bundled",
    protocol: 2,
  });
  expect(parseCliVersionInfo("ear 0.9.0 (schema v1)\n")).toEqual({
    version: "0.9.0",
    channel: null,
    protocol: null,
  });
  expect(parseCliVersionInfo("something else")).toBe(null);

  expect(parseCliVersion("ear 0.3.0 (standalone; protocol 1)\n")).toBe("0.3.0");
  expect(parseCliVersion("ear 0.9.0 (schema v1)\n")).toBe("0.9.0");
  expect(parseCliVersion("something else")).toBe(null);

  expect(cliStateFor(null, 1)).toBe("missing");
  expect(cliStateFor({ version: "0.9.0", channel: null, protocol: null }, 1)).toBe("mismatched");
  expect(cliStateFor({ version: "0.3.0", channel: "standalone", protocol: 1 }, 1)).toBe("current");
  expect(cliStateFor({ version: "0.1.0", channel: "bundled", protocol: 1 }, 1)).toBe("current");
  expect(cliStateFor({ version: "0.3.0", channel: "standalone", protocol: 2 }, 1)).toBe("mismatched");
  expect(cliStateFor({ version: "0.1.0", channel: "bundled", protocol: 2 }, 1)).toBe("mismatched");
  expect(EXPECTED_CLI_PROTOCOL).toBe(1);
});

test("bundled CLI paths per platform", () => {
  expect(bundledCliCandidates("macos", "/h")).toEqual([
    "/Applications/Ear.app/Contents/Helpers/ear",
    "/h/Applications/Ear.app/Contents/Helpers/ear",
  ]);
  expect(bundledCliCandidates("linux", "/h")).toEqual([
    "asset:/@ear/ear",
    "/h/.local/share/ear/Ear/ear",
  ]);
  expect(bundledCliCandidates("windows", "/h")).toEqual([
    "asset:/@ear/ear.exe",
    "ear.exe",
  ]);
});

test("missing CLI shows the prompt and a Settings Install button that runs install-cli and refreshes", async () => {
  const app = await open("./ui/cliCheckFixture.tsx");
  await app.press("Launch missing");
  await app.waitFor(m.cliPromptTitle);
  expect(has(app.texts(), m.cliMissing)).toBe(true);

  await app.press(m.cliInstall);
  await app.waitFor(m.cliCurrent("0.0.0"));
  expect(has(app.texts(), "install-cli")).toBe(true);
  expect(has(app.texts(), m.cliPromptTitle)).toBe(false);
});

test("legacy or mismatched protocol CLI offers Relink", async () => {
  const app = await open("./ui/cliCheckFixture.tsx");
  await app.press("Launch old");
  await app.waitFor(m.cliMismatched("0.0.1", "0.0.0"));
  expect(app.shows(`label:${m.cliRelink}`)).toBe(true);
});

test("current bundled CLI shows no prompt", async () => {
  const app = await open("./ui/cliCheckFixture.tsx");
  await app.press("Launch current");
  await app.waitFor(m.cliCurrent("0.0.0"));
  expect(has(app.texts(), m.cliPromptTitle)).toBe(false);
});

test("standalone CLI with matching protocol is treated as current and never prompts", async () => {
  const app = await open("./ui/cliCheckFixture.tsx");
  await app.press("Launch standalone");
  await app.waitFor(m.cliCurrent("0.3.0"));
  expect(has(app.texts(), m.cliPromptTitle)).toBe(false);
});

test("Don't remind me persists and leaves only the Settings row", async () => {
  const app = await open("./ui/cliCheckFixture.tsx");
  await app.press("Launch missing");
  await app.waitFor(m.cliPromptTitle);
  await app.press(m.cliPromptNever);
  expect(has(app.texts(), m.cliPromptTitle)).toBe(false);
  expect(has(app.texts(), m.cliMissing)).toBe(true);

  // A later launch (state re-check) does not bring the prompt back.
  await app.press("Launch old");
  await app.waitFor(m.cliMismatched("0.0.1", "0.0.0"));
  expect(has(app.texts(), m.cliPromptTitle)).toBe(false);
});

test("cliReminderDismissed survives settings normalization and defaults to false", () => {
  expect(normalizeSettings({}).cliReminderDismissed).toBe(false);
  expect(normalizeSettings({ cliReminderDismissed: true }).cliReminderDismissed).toBe(true);
  expect(normalizeSettings({ cliReminderDismissed: "yes" as never }).cliReminderDismissed).toBe(false);
});
