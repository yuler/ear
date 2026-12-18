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
            ShortcutItem(id: "omnibar", keys: ["⌘", "L"], label: String(localized: "shortcuts.focus_omnibar")),
            ShortcutItem(id: "settings", keys: ["⌘", ","], label: String(localized: "shortcuts.open_settings")),
            ShortcutItem(id: "help", keys: ["?"], label: String(localized: "shortcuts.open_shortcuts")),
            ShortcutItem(id: "batch", keys: ["X"], label: String(localized: "shortcuts.toggle_batch")),
            ShortcutItem(id: "refresh", keys: ["⌘", "R"], label: String(localized: "action.refresh")),
        ]
    }

    private var playerShortcuts: [ShortcutItem] {
        [
            ShortcutItem(id: "play", keys: ["Space"], label: String(localized: "player.play_pause")),
            ShortcutItem(id: "prev", keys: ["[" , "←"], label: String(localized: "player.prev_sentence")),
            ShortcutItem(id: "next", keys: ["]", "→"], label: String(localized: "player.next_sentence")),
            ShortcutItem(id: "repeat", keys: ["R"], label: String(localized: "player.repeat_sentence")),
            ShortcutItem(id: "blind", keys: ["B"], label: String(localized: "studio.blind_flow_hint")),
            ShortcutItem(id: "loop", keys: ["L"], label: String(localized: "studio.loop_dojo_hint")),
            ShortcutItem(id: "studio", keys: ["S"], label: String(localized: "player.toggle_studio")),
            ShortcutItem(id: "mute", keys: ["M"], label: String(localized: "player.mute")),
            ShortcutItem(id: "rate", keys: ["0"], label: String(localized: "shortcuts.reset_rate")),
            ShortcutItem(id: "back", keys: ["Esc"], label: String(localized: "action.back_to_library")),
        ]
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                shortcutSection(title: String(localized: "shortcuts.section.global"), items: globalShortcuts, theme: theme)
                shortcutSection(title: String(localized: "shortcuts.section.player"), items: playerShortcuts, theme: theme)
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
