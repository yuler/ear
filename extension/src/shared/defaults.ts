import { ext } from "./browser";
import type { UserDefaults } from "./protocol";

const STORAGE_KEY = "ear_extension_defaults";
const FALLBACK: UserDefaults = { quality: "720p", captionTrack: null };

export async function getDefaults(): Promise<UserDefaults> {
  try {
    const res = await ext.storage.local.get(STORAGE_KEY);
    const saved = res?.[STORAGE_KEY];
    if (saved && typeof saved === "object") {
      return {
        quality: typeof saved.quality === "string" && saved.quality ? saved.quality : FALLBACK.quality,
        captionTrack: typeof saved.captionTrack === "string" ? saved.captionTrack : null,
      };
    }
  } catch {
    // ignore storage errors
  }
  return { ...FALLBACK };
}

export async function saveDefaults(next: UserDefaults): Promise<void> {
  try {
    await ext.storage.local.set({ [STORAGE_KEY]: next });
  } catch {
    // ignore storage errors
  }
}
