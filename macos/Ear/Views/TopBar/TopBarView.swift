import AppKit
import SwiftUI

/// Unified 48pt top bar shared by Library and Discover (hidden in Player).
/// Matches `desktop/ui/TopBar.tsx` 1:1:
/// traffic lights clearance -> 36×36 EarMark button -> max-760pt left-aligned Omnibar (⌘L) -> Settings gear button.
struct TopBarView: View {
    @Environment(\.colorScheme) private var colorScheme

    static let height: CGFloat = 48
    static let leadingInset: CGFloat = 78
    static let trailingInset: CGFloat = 16
    static let logoSize: CGFloat = 36
    static let barSpacing: CGFloat = 12
    static let omnibarMaxWidth: CGFloat = 760

    /// Horizontal offset from window leading edge to the Omnibar's left edge.
    static var omnibarLeadingOffset: CGFloat {
        leadingInset + logoSize + barSpacing
    }

    /// Horizontal offset from window trailing edge to the Omnibar's right edge.
    static var omnibarTrailingOffset: CGFloat {
        trailingInset + 32 + barSpacing
    }

    @Binding var omnibarText: String
    var isOmnibarFocused: FocusState<Bool>.Binding

    let isLinkText: Bool
    let isParsing: Bool
    let showClipboardPasteButton: Bool
    let isSettingsOpen: Bool
    let hasUpdateDot: Bool
    let placeholder: String
    var isGroupRunning: Bool = false
    var onlineGroupPeerCount: Int = 0

    let onLogoPress: () -> Void
    let onSubmit: () -> Void
    let onClear: () -> Void
    let onPasteClipboard: () -> Void
    let onOpenSettings: () -> Void
    var onOpenGroupSettings: (() -> Void)? = nil

    @State private var logoHovered = false
    @State private var groupHovered = false
    @State private var settingsHovered = false

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: Self.barSpacing) {
            // EarMark Loop Resonance logo button (36×36 rounded-xl)
            Button(action: onLogoPress) {
                EarMarkView(size: 19, isHighlighted: logoHovered, animated: logoHovered)
                    .frame(width: Self.logoSize, height: Self.logoSize)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(logoHovered ? theme.accent : theme.well)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(theme.line, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .onHover { logoHovered = $0 }
            .help(L("action.back_to_library"))

            // Global Omnibar (left-aligned, capped at 760pt like Desktop)
            HStack(spacing: 0) {
                HStack(spacing: 10) {
                    EarIcon(isLinkText ? .link : .search, size: 15)
                        .foregroundStyle(theme.muted)

                    TextField(placeholder, text: $omnibarText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .foregroundStyle(theme.foreground)
                        .focused(isOmnibarFocused)
                        .onSubmit(onSubmit)

                    if isParsing {
                        ProgressView()
                            .controlSize(.small)
                    } else if !omnibarText.isEmpty {
                        Button(action: onClear) {
                            EarIcon(.x, size: 10)
                                .foregroundStyle(theme.foreground)
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(theme.dim.opacity(0.4)))
                        }
                        .buttonStyle(.plain)
                        .help(L("action.clear_selection"))
                    } else {
                        HStack(spacing: 6) {
                            if showClipboardPasteButton {
                                Button(action: onPasteClipboard) {
                                    EarIcon(.clipboard, size: 13)
                                        .foregroundStyle(theme.muted)
                                        .frame(width: 24, height: 24)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.clear))
                                }
                                .buttonStyle(.plain)
                                .help(L("topbar.paste_clipboard"))
                            }
                            KeycapBadge("⌘L")
                        }
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(theme.well)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(theme.line, lineWidth: 1)
                )
                .frame(maxWidth: Self.omnibarMaxWidth)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            // Subtle Group status pill when Hub server is running
            if isGroupRunning {
                Button {
                    (onOpenGroupSettings ?? onOpenSettings)()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(onlineGroupPeerCount > 0 ? theme.ready : theme.brand)
                            .frame(width: 6, height: 6)
                        Text(
                            onlineGroupPeerCount > 0
                                ? "\(L("topbar.group")) · \(onlineGroupPeerCount)"
                                : L("topbar.group")
                        )
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.foreground)
                        .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(
                        Capsule()
                            .fill(groupHovered ? theme.accent : theme.well)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(theme.line, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .onHover { groupHovered = $0 }
                .help(L("topbar.group_hint"))
            }

            // Settings gear button (right-aligned, with brand-blue update dot)
            Button(action: onOpenSettings) {
                ZStack(alignment: .topTrailing) {
                    EarIcon(.settings, size: 16)
                        .foregroundStyle(isSettingsOpen ? theme.brand : theme.muted)
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSettingsOpen || settingsHovered ? theme.well : Color.clear)
                        )

                    if hasUpdateDot {
                        Circle()
                            .fill(theme.brand)
                            .frame(width: 8, height: 8)
                            .offset(x: -4, y: 4)
                    }
                }
            }
            .buttonStyle(.plain)
            .onHover { settingsHovered = $0 }
            .help(L("topbar.settings_hint"))
        }
        // Leading 78pt clears macOS window traffic lights under `.hiddenTitleBar`
        .padding(.leading, Self.leadingInset)
        .padding(.trailing, Self.trailingInset)
        .frame(height: Self.height)
        .background(theme.ground)
    }
}
