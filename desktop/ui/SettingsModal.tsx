import { keymap, Scroll, Text, View } from "nsh";
import { Button } from "nsh/base";
import { CURRENT_APP_VERSION, globalUpdateAvailable } from "../updater";
import { SettingsView, type SettingsTab } from "../views/SettingsView";
import { Icon, type IconName } from "./Icon";
import { t, type I18nMessages } from "./i18n";
import { settings } from "./settings";
import { shellT } from "./shellI18n";

export type { SettingsTab };

export type SettingsModalProps = {
  open: () => boolean;
  activeTab: () => SettingsTab;
  onSelectTab: (tab: SettingsTab) => void;
  onClose: () => void;
};

type NavItem = {
  id: SettingsTab;
  icon: IconName;
  label: (m: I18nMessages) => string;
  kbd?: string;
  hasDot?: () => boolean;
};

const NAV_ITEMS: readonly NavItem[] = [
  { id: "general", icon: "sliders", label: (m) => m.settingsTabGeneral },
  { id: "mirror", icon: "smartphone", label: (m) => m.settingsTabMirror },
  {
    id: "system",
    icon: "terminal",
    label: (m) => m.settingsTabSystem,
    hasDot: () => globalUpdateAvailable(),
  },
  {
    id: "shortcuts",
    icon: "keyboard",
    label: (m) => m.settingsTabShortcuts,
    kbd: "?",
  },
];

function SettingsModalDialog(props: {
  activeTab: () => SettingsTab;
  onSelectTab: (tab: SettingsTab) => void;
  onClose: () => void;
}) {
  const m = () => t(settings().language);
  const activeItem = () =>
    NAV_ITEMS.find((it) => it.id === props.activeTab()) ?? NAV_ITEMS[0]!;

  keymap.bind(
    {
      escape: props.onClose,
      // Suppress underlying library/player shortcuts while modal is open;
      // shift+/ and F1 are coordinated centrally in App's overlay stack.
      space: () => {},
      enter: () => {},
      delete: () => {},
      backspace: () => {},
      up: () => {},
      down: () => {},
      left: () => {},
      right: () => {},
      "shift+left": () => {},
      "shift+right": () => {},
      j: () => {},
      l: () => {},
      o: () => {},
      x: () => {},
      a: () => {},
      r: () => {},
      m: () => {},
      b: () => {},
      c: () => {},
      "[": () => {},
      "]": () => {},
      "0": () => {},
    },
    { when: "notEditing" },
  );

  return (
    <View class="fixed inset-0 z-50 flex-col items-center justify-center bg-black/60 backdrop-blur-md p-4 sm:p-6">
      <Button
        onPress={props.onClose}
        class="absolute inset-0 cursor-default"
        accessibilityLabel="Close settings overlay"
      />

      <View
        style={{ height: 500, maxHeight: "85%" }}
        class="relative z-10 w-full max-w-[680px] flex-row overflow-hidden rounded-2xl border border-line bg-background shadow-2xl"
        accessibilityLabel={shellT().settings}
      >
        {/* Left Sidebar (184px) */}
        <View class="w-[184px] shrink-0 flex-col border-r border-line bg-well">
          <View class="shrink-0 flex-row items-center gap-2 px-4 pt-4 pb-3">
            <Icon name="settings" size={14} tone="muted-foreground" />
            <Text class="text-[13px] font-semibold text-foreground">
              {shellT().settings}
            </Text>
          </View>

          <View class="flex-1 flex-col gap-0.5 px-2">
            {NAV_ITEMS.map((item) => {
              const active = () => props.activeTab() === item.id;
              const label = () => item.label(m());
              return (
                <Button
                  onPress={() => props.onSelectTab(item.id)}
                  accessibilityLabel={label()}
                  selected={active()}
                  class={`flex-row items-center gap-2 rounded-lg px-2.5 py-2 transition ${
                    active()
                      ? "bg-raised shadow-2xs"
                      : "bg-transparent hover:bg-raised/60"
                  }`}
                >
                  <Icon
                    name={item.icon}
                    size={14}
                    tone={active() ? "foreground" : "muted-foreground"}
                  />
                  <Text
                    class={`min-w-0 flex-1 truncate text-xs ${
                      active()
                        ? "font-semibold text-foreground"
                        : "font-medium text-muted-foreground"
                    }`}
                  >
                    {label()}
                  </Text>
                  <If when={Boolean(item.hasDot?.())}>
                    <View
                      class="h-2 w-2 shrink-0 rounded-full bg-brand"
                      accessibilityLabel="Update available"
                    />
                  </If>
                  <If when={Boolean(item.kbd)}>
                    <View class="shrink-0 items-center justify-center rounded border border-line bg-background px-1.5 py-0.5">
                      <Text class="font-mono text-[10px] font-semibold text-muted-foreground">
                        {item.kbd}
                      </Text>
                    </View>
                  </If>
                </Button>
              );
            })}
          </View>

          <View class="shrink-0 border-t border-line/60 px-4 py-2.5">
            <Text class="font-mono text-[11px] text-dim">
              {`Ear v${CURRENT_APP_VERSION}`}
            </Text>
          </View>
        </View>

        {/* Right Content Pane */}
        <View class="min-w-0 flex-1 flex-col bg-background">
          <View class="shrink-0 flex-row items-center justify-between border-b border-line px-5 py-3.5">
            <Text class="text-sm font-semibold text-foreground">
              {activeItem().label(m())}
            </Text>
            <Button
              onPress={props.onClose}
              class="h-7 w-7 items-center justify-center rounded-lg border border-line bg-well transition hover:bg-accent active:scale-95"
              accessibilityLabel={shellT().close}
            >
              <Icon name="x" size={13} tone="foreground" />
            </Button>
          </View>

          <Scroll class="min-h-0 flex-1">
            <SettingsView embedded section={props.activeTab} />
          </Scroll>
        </View>
      </View>
    </View>
  );
}

export function SettingsModal(props: SettingsModalProps) {
  return (
    <If when={props.open()}>
      <SettingsModalDialog
        activeTab={props.activeTab}
        onSelectTab={props.onSelectTab}
        onClose={props.onClose}
      />
    </If>
  );
}
