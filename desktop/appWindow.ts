import { colorScheme, effect, platform } from "nsh";
import {
  Application,
  currentWindow,
  isAvailable,
  Menu,
  type MenuItem,
  type WindowRef,
} from "nsh/desktop";
import { isDevMode } from "./env";
import { mediaRoot, openDirectoryOrToast } from "./library/paths";
import { settings, updateSettings } from "./ui/settings";
import { shellT } from "./ui/shellI18n";
import type { AppPage } from "./ui/TopBar";

/**
 * Configures the main window chrome and platform lifecycle:
 * - Size (1200×800, min 800×560) and restoring bounds come from nsh.json `"window"`.
 * - macOS hides the title bar, hides (instead of destroying) the window on close so
 *   background downloads / LAN mirror keep running, and restores it on Dock reopen.
 * - Windows & Linux use an auto-hidden menu bar (Alt reveals it; menu shortcuts stay active).
 */
export function setupWindowChrome(): WindowRef | null {
  if (!isAvailable) return null;
  let win: WindowRef | null = null;
  try {
    win = currentWindow();
    if (platform.os === "macos") {
      win.set({
        titleBar: { style: "hidden", height: 44 },
        closeOnPress: false,
      });
      win.on("closePress", () => {
        win?.hide();
      });
    } else {
      Menu.setMenuBar("autoHide");
    }
  } catch {
    // outside a window (tests)
  }

  if (win) {
    const capturedWin = win;
    effect(() =>
      Application.on("reopen", () => {
        capturedWin.show();
        capturedWin.focus();
      }),
    );
  }

  return win;
}

function pageTitle(page: AppPage): string {
  const t = shellT();
  return page === "discover" ? t.discover : t.library;
}

export interface AppMenuDeps {
  page: AppPage;
  libraryLabel: string;
  discoverLabel: string;
  selectPage: (page: AppPage) => void;
  toggleSettings: () => void;
  focusLink: () => void;
  readClipboard: () => void;
  openDownloadFolder: () => void;
  toggleAppearance: () => void;
  toggleShortcuts: () => void;
}

/**
 * Builds the standard platform application menu so every platform-conventional
 * shortcut (Cmd+W/Q/H/M, Ctrl+W/Q, F11, Edit roles) works consistently.
 */
export function buildApplicationMenu(
  deps: AppMenuDeps,
  os: string = platform.os,
): MenuItem[] {
  const isMac = os === "macos";

  const fileActions: MenuItem[] = [
    { label: "Search or Paste Link", shortcut: "mod+l", onSelect: deps.focusLink },
    { label: "Read Link from Clipboard", onSelect: deps.readClipboard },
    { label: "Open Download Folder", onSelect: deps.openDownloadFolder },
  ];

  const appMenu: MenuItem[] = isMac
    ? [
        {
          label: "Ear",
          submenu: [
            { role: "about" },
            { type: "separator" },
            { label: "Settings…", shortcut: "mod+,", onSelect: deps.toggleSettings },
            { type: "separator" },
            { role: "hide" },
            { role: "hideOthers" },
            { role: "showAll" },
            { type: "separator" },
            { role: "quit" },
          ],
        },
      ]
    : [];

  const fileMenu: MenuItem = {
    label: "File",
    submenu: isMac
      ? [...fileActions, { type: "separator" }, { role: "close" }]
      : [
          ...fileActions,
          { type: "separator" },
          { label: "Settings…", shortcut: "mod+,", onSelect: deps.toggleSettings },
          { type: "separator" },
          { role: "close" },
          { role: "quit" },
        ],
  };

  return [
    ...appMenu,
    fileMenu,
    {
      label: "Edit",
      submenu: [
        { role: "undo" },
        { role: "redo" },
        { type: "separator" },
        { role: "cut" },
        { role: "copy" },
        { role: "paste" },
        { role: "selectAll" },
      ],
    },
    {
      label: "View",
      submenu: [
        {
          label: deps.libraryLabel,
          shortcut: "mod+1",
          checked: deps.page === "library",
          onSelect: () => deps.selectPage("library"),
        },
        {
          label: deps.discoverLabel,
          shortcut: "mod+2",
          checked: deps.page === "discover",
          onSelect: () => deps.selectPage("discover"),
        },
        { type: "separator" },
        { label: "Switch Appearance", onSelect: deps.toggleAppearance },
        { type: "separator" },
        { role: "toggleFullScreen" },
      ],
    },
    {
      label: "Window",
      submenu: [{ role: "minimize" }, { role: "zoom" }],
    },
    {
      label: "Help",
      submenu: [
        { label: "Keyboard Shortcuts", shortcut: "shift+/", onSelect: deps.toggleShortcuts },
      ],
    },
  ];
}

/** Keeps the window title and the application menu in step with the page. */
export function installAppMenu(deps: {
  windowRef?: WindowRef | null;
  activePage: () => AppPage;
  selectPage: (page: AppPage) => void;
  toggleSettings: () => void;
  focusLink: () => void;
  readClipboard: () => void;
  toggleShortcuts: () => void;
}): void {
  effect(() => {
    if (!isAvailable) return;
    const page = deps.activePage();
    try {
      const prefix = isDevMode() ? "Ear [DEV]" : "Ear";
      deps.windowRef?.set({ title: `${prefix} — ${pageTitle(page)}` });
    } catch {
      // outside a window (tests)
    }

    const t = shellT();
    Menu.setApplicationMenu(
      buildApplicationMenu({
        page,
        libraryLabel: t.library,
        discoverLabel: t.discover,
        selectPage: deps.selectPage,
        toggleSettings: deps.toggleSettings,
        focusLink: deps.focusLink,
        readClipboard: deps.readClipboard,
        openDownloadFolder: () =>
          void openDirectoryOrToast(mediaRoot(settings().downloadFolder)),
        toggleAppearance: () =>
          updateSettings({ appearance: colorScheme() === "dark" ? "light" : "dark" }),
        toggleShortcuts: deps.toggleShortcuts,
      }),
    );
  });
}
