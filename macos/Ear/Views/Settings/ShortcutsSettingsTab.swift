import SwiftUI

/// Embedded keyboard shortcuts reference tab inside the split Settings modal (`?`).
struct ShortcutsSettingsTab: View {
    @Environment(\.colorScheme) private var colorScheme

    private struct ShortcutItem: Identifiable {
        let id: String
        let keys: [String]
        let label: String
    }

    private var globalShortcuts: [ShortcutItem] {
        [
            ShortcutItem(id: "nav-lib", keys: ["⌘", "1"], label: L("shortcuts.nav_library")),
            ShortcutItem(id: "nav-disc", keys: ["⌘", "2"], label: L("shortcuts.nav_discover")),
            ShortcutItem(id: "omnibar", keys: ["⌘", "L"], label: L("shortcuts.focus_omnibar")),
            ShortcutItem(id: "settings", keys: ["⌘", ","], label: L("shortcuts.open_settings")),
            ShortcutItem(id: "help", keys: ["?"], label: L("shortcuts.open_shortcuts")),
            ShortcutItem(id: "refresh", keys: ["⌘", "R"], label: L("action.refresh")),
        ]
    }

    private var libraryShortcuts: [ShortcutItem] {
        [
            ShortcutItem(id: "lib-nav", keys: ["↑", "↓", "←", "→"], label: L("shortcuts.library_navigate")),
            ShortcutItem(id: "lib-open", keys: ["Enter"], label: L("shortcuts.library_open")),
            ShortcutItem(id: "batch", keys: ["X"], label: L("shortcuts.toggle_batch")),
            ShortcutItem(id: "lib-all", keys: ["A"], label: L("shortcuts.library_select_all")),
            ShortcutItem(id: "lib-finder", keys: ["O"], label: L("action.reveal_in_finder")),
            ShortcutItem(id: "lib-del", keys: ["⌫"], label: L("shortcuts.library_delete")),
        ]
    }

    private var playerShortcuts: [ShortcutItem] {
        [
            ShortcutItem(id: "play", keys: ["Space"], label: L("player.play_pause")),
            ShortcutItem(id: "prev", keys: ["←"], label: L("player.prev_sentence")),
            ShortcutItem(id: "next", keys: ["→"], label: L("player.next_sentence")),
            ShortcutItem(id: "seek", keys: ["J", "L"], label: "±10s"),
            ShortcutItem(id: "vol", keys: ["↑", "↓"], label: L("shortcuts.volume_adjust")),
            ShortcutItem(id: "repeat", keys: ["R"], label: L("player.repeat_sentence")),
            ShortcutItem(id: "rate-step", keys: ["[", "]"], label: L("player.playback_speed")),
            ShortcutItem(id: "rate-reset", keys: ["0"], label: L("shortcuts.reset_rate")),
            ShortcutItem(id: "mask", keys: ["M"], label: L("studio.blind_flow_hint")),
            ShortcutItem(id: "bilingual", keys: ["B"], label: L("studio.bilingual")),
            ShortcutItem(id: "blocker", keys: ["⇧", "B"], label: L("shortcuts.toggle_blocker")),
            ShortcutItem(id: "studio", keys: ["C"], label: L("shortcuts.toggle_subtitles")),
            ShortcutItem(id: "back", keys: ["Esc"], label: L("action.back_to_library")),
        ]
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                shortcutSection(title: L("shortcuts.section.global"), items: globalShortcuts, theme: theme)
                shortcutSection(title: L("shortcuts.section.library"), items: libraryShortcuts, theme: theme)
                shortcutSection(title: L("shortcuts.section.player"), items: playerShortcuts, theme: theme)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }

    private func shortcutSection(title: String, items: [ShortcutItem], theme: EarTheme) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.muted)
                .padding(.bottom, 6)

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                HStack {
                    Text(item.label)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.foreground)
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(item.keys, id: \.self) { key in
                            KeycapBadge(key)
                        }
                    }
                }
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) {
                    if idx < items.count - 1 {
                        Rectangle().fill(theme.line).frame(height: 1)
                    }
                }
            }
        }
    }
}
