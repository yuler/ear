import { keymap, mount, signal, Text, View } from "nsh";
import { Button } from "nsh/base";
import {
  globalUpdateApplying,
  globalUpdateAvailable,
  globalUpdateError,
  globalUpdateModalOpen,
  globalUpdateResult,
  globalUpdateStatus,
  recordUpdateTransfer,
  resetUpdateTransfer,
} from "../updater";
import { ShortcutsModal } from "./ShortcutsModal";
import { UpdateModal } from "./UpdateModal";

export function UpdateModalFixture() {
  const showShortcutsModal = signal(false);

  const toggleShortcutsModal = () => {
    if (globalUpdateModalOpen()) return;
    showShortcutsModal.set(!showShortcutsModal());
  };

  keymap.bind(
    {
      "shift+/": toggleShortcutsModal,
      f1: toggleShortcutsModal,
    },
    { when: "notEditing" },
  );

  const triggerUpdate = () => {
    globalUpdateResult.set({
      hasUpdate: true,
      isIncremental: true,
      currentVersion: "0.0.22",
      latestVersion: "0.0.25",
      currentBuild: 39,
      latestBuild: 42,
      changelog: "",
      changelogItems: [
        "🐛 [macos] Fix sidebar traffic-light overlap and add macOS app icon (#21)",
        "🐛 [release] Fix macOS bundle CLI overwrite and version injection (#20)",
        "✨ [shortcuts] Universal keyboard navigation and cheat sheet modal (#19)",
      ],
      packageUpdate: {
        version: "0.0.25",
        build: 42,
        size: Math.round(12.4 * 1024 * 1024),
      },
    });
    globalUpdateAvailable.set(true);
    globalUpdateStatus.set("available");
    globalUpdateError.set(null);
    globalUpdateModalOpen.set(true);
  };

  const simulateDownload = () => {
    const total = Math.round(48 * 1024 * 1024);
    globalUpdateApplying.set(true);
    globalUpdateStatus.set("downloading");
    resetUpdateTransfer();
    recordUpdateTransfer({ received: 0, total }, 0);
    recordUpdateTransfer(
      { received: Math.round(12.4 * 1024 * 1024), total },
      1000,
    );
  };

  return (
    <View class="relative h-full w-full p-4">
      <Button onPress={triggerUpdate}>
        <Text>Trigger Update</Text>
      </Button>
      <Button
        onPress={() => {
          triggerUpdate();
          simulateDownload();
        }}
      >
        <Text>Simulate Download</Text>
      </Button>
      <Button onPress={toggleShortcutsModal}>
        <Text>Open Shortcuts</Text>
      </Button>
      <If when={!globalUpdateModalOpen()}>
        <Text>Modal Closed</Text>
      </If>
      <ShortcutsModal
        open={showShortcutsModal}
        onClose={() => showShortcutsModal.set(false)}
      />
      <UpdateModal />
    </View>
  );
}

mount(UpdateModalFixture);
