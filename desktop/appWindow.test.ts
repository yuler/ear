import { expect, test } from "nsh/test";
import type { MenuItem } from "nsh/desktop";
import { buildApplicationMenu, type AppMenuDeps } from "./appWindow";

function makeDeps(page: "library" | "discover" = "library"): AppMenuDeps {
  return {
    page,
    libraryLabel: "Library",
    discoverLabel: "Discover",
    selectPage: () => {},
    toggleSettings: () => {},
    focusLink: () => {},
    readClipboard: () => {},
    openDownloadFolder: () => {},
    toggleAppearance: () => {},
    toggleShortcuts: () => {},
  };
}

function submenuRoles(menu: MenuItem | undefined): string[] {
  if (!menu || !("submenu" in menu) || !menu.submenu) return [];
  return menu.submenu
    .filter((item): item is Extract<MenuItem, { role?: string }> => Boolean(item && "role" in item && item.role))
    .map((item) => item.role!);
}

function topLabels(menus: MenuItem[]): string[] {
  return menus
    .filter((item): item is Extract<MenuItem, { label?: string }> => "label" in item && Boolean(item.label))
    .map((item) => item.label!);
}

test("macOS menu separates the Ear app menu from File and covers all standard roles", () => {
  const menus = buildApplicationMenu(makeDeps("library"), "macos");

  expect(topLabels(menus)).toEqual(["Ear", "File", "Edit", "View", "Window", "Help"]);

  expect(submenuRoles(menus[0])).toEqual(["about", "hide", "hideOthers", "showAll", "quit"]);
  expect(submenuRoles(menus[1])).toEqual(["close"]);
  expect(submenuRoles(menus[2])).toEqual(["undo", "redo", "cut", "copy", "paste", "selectAll"]);
  expect(submenuRoles(menus[3])).toEqual(["toggleFullScreen"]);
  expect(submenuRoles(menus[4])).toEqual(["minimize", "zoom"]);
});

test("Windows and Linux menus omit macOS-only app roles and expose close, quit, edit, and window roles", () => {
  for (const os of ["windows", "linux"] as const) {
    const menus = buildApplicationMenu(makeDeps("discover"), os);

    expect(topLabels(menus)).toEqual(["File", "Edit", "View", "Window", "Help"]);

    expect(submenuRoles(menus[0])).toEqual(["close", "quit"]);
    expect(submenuRoles(menus[1])).toEqual(["undo", "redo", "cut", "copy", "paste", "selectAll"]);
    expect(submenuRoles(menus[2])).toEqual(["toggleFullScreen"]);
    expect(submenuRoles(menus[3])).toEqual(["minimize", "zoom"]);

    const allRoles = menus.flatMap((m) => submenuRoles(m));
    expect(allRoles).not.toContain("about");
    expect(allRoles).not.toContain("hide");
    expect(allRoles).not.toContain("hideOthers");
    expect(allRoles).not.toContain("showAll");
  }
});
