// Minimal cross-browser WebExtension API accessor (Chromium chrome.* & Firefox browser.*).
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export const ext: any = (globalThis as any).browser ?? (globalThis as any).chrome;
