import AppKit
import SwiftUI

/// Unified 48pt top bar shared by Library and Discover (hidden in Player).
/// Matches `09-desktop` and `desktop/ui/TopBar.tsx`:
/// traffic lights clearance -> 34×34 EarMark button -> Omnibar (⌘L) -> Settings gear button.
struct TopBarView: View {
    @Environment(\.colorScheme) private var colorScheme

    @Binding var omnibarText: String
    var isOmnibarFocused: FocusState<Bool>.Binding

    let isLinkText: Bool
    let isParsing: Bool
    let showClipboardPasteButton: Bool
    let isSettingsOpen: Bool
    let hasUpdateDot: Bool
    let placeholder: String

    let onLogoPress: () -> Void
    let onSubmit: () -> Void
    let onClear: () -> Void
    let onPasteClipboard: () -> Void
    let onOpenSettings: () -> Void

    @State private var logoHovered = false
    @State private var settingsHovered = false

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 12) {
            // EarMark Loop Resonance logo button (34x34 rounded square)
            Button(action: onLogoPress) {
                EarMarkView(size: 18, isHighlighted: logoHovered)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(logoHovered ? theme.accent : theme.well)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(theme.line, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .onHover { logoHovered = $0 }
            .help(String(localized: "action.back_to_library"))

            // Global Omnibar (Search + YouTube URL parser)
            HStack(spacing: 8) {
                Image(systemName: isLinkText ? "link" : "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isLinkText ? theme.brand : theme.muted)

                TextField(placeholder, text: $omnibarText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.foreground)
                    .focused(isOmnibarFocused)
                    .onSubmit(onSubmit)

                if isParsing {
                    ProgressView()
                        .controlSize(.small)
                } else if !omnibarText.isEmpty {
                    Button(action: onClear) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(theme.foreground)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(theme.dim.opacity(0.35)))
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "action.clear_selection"))
                } else {
                    HStack(spacing: 6) {
                        if showClipboardPasteButton {
                            Button(action: onPasteClipboard) {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.muted)
                                    .frame(width: 22, height: 22)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.clear))
                            }
                            .buttonStyle(.plain)
                            .help(String(localized: "topbar.paste_clipboard"))
                        }
                        KeycapBadge("⌘L")
                    }
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(theme.well)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isOmnibarFocused.wrappedValue ? theme.brand.opacity(0.75) : theme.line,
                        lineWidth: 1
                    )
            )

            // Settings gear button (right-aligned, with brand-blue update dot)
            Button(action: onOpenSettings) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSettingsOpen ? theme.brand : theme.muted)
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSettingsOpen ? theme.brandSoft : (settingsHovered ? theme.accent : Color.clear))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(isSettingsOpen ? theme.brand.opacity(0.5) : Color.clear, lineWidth: 1)
                        )

                    if hasUpdateDot {
                        Circle()
                            .fill(theme.brand)
                            .frame(width: 7, height: 7)
                            .overlay(Circle().stroke(theme.ground, lineWidth: 1.5))
                            .offset(x: -3, y: 3)
                    }
                }
            }
            .buttonStyle(.plain)
            .onHover { settingsHovered = $0 }
            .help(String(localized: "topbar.settings_hint"))
        }
        // Leading 78pt clears macOS window traffic lights under `.hiddenTitleBar`
        .padding(.leading, 78)
        .padding(.trailing, 16)
        .frame(height: 48)
        .background(theme.ground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }
}
