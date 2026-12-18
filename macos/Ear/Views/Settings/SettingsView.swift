// General & System settings panes and shared row helpers live in `SettingsPanes.swift`.
import SwiftUI

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general
    case mirror
    case system
    case shortcuts

    public var id: String { rawValue }
}

/// Split Settings modal (`680×500`) aligned with `09-desktop` 04a/04b/04c.
/// Displayed as an in-window modal overlay (`onClose != nil`) or in the fallback macOS Settings scene.
struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme

    @Bindable var settings: AppSettings
    let paths: DataPaths
    let mirrorService: MirrorService
    let diagnosticsService: CLIDiagnosticsService
    @Bindable var updaterController: UpdaterController

    @Binding var selectedTab: SettingsTab
    var onClose: (() -> Void)? = nil

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 0) {
            sidebar(theme: theme)
            mainPane(theme: theme)
        }
        .frame(width: 680, height: 500)
        .background(theme.ground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.line, lineWidth: 1)
        )
        .shadow(color: theme.shadow, radius: 30, y: 14)
    }

    private func sidebar(theme: EarTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.foreground)
                Text(String(localized: "settings.title"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.foreground)
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)
            .padding(.bottom, 4)

            VStack(spacing: 3) {
                navItem(
                    tab: .general,
                    icon: "slider.horizontal.3",
                    label: String(localized: "settings.nav.general"),
                    theme: theme
                )
                navItem(
                    tab: .mirror,
                    icon: "iphone.radiowaves.left.and.right",
                    label: String(localized: "settings.nav.mirror"),
                    theme: theme
                )
                navItem(
                    tab: .system,
                    icon: "terminal",
                    label: String(localized: "settings.nav.system"),
                    showDot: updaterController.canCheckForUpdates && updaterController.isAvailable,
                    theme: theme
                )
                navItem(
                    tab: .shortcuts,
                    icon: "keyboard",
                    label: String(localized: "settings.nav.shortcuts"),
                    kbd: "?",
                    theme: theme
                )
            }

            Spacer(minLength: 0)

            Text("Ear v\(appShortVersion)")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(theme.dim)
                .padding(.horizontal, 8)
                .padding(.top, 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 14)
        .frame(width: 184)
        .frame(maxHeight: .infinity)
        .background(theme.well)
        .overlay(alignment: .trailing) {
            Rectangle().fill(theme.line).frame(width: 1)
        }
    }

    private func navItem(
        tab: SettingsTab,
        icon: String,
        label: String,
        showDot: Bool = false,
        kbd: String? = nil,
        theme: EarTheme
    ) -> some View {
        let isOn = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(width: 16)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if showDot {
                    Circle()
                        .fill(theme.brand)
                        .frame(width: 6, height: 6)
                }
                if let kbd {
                    KeycapBadge(kbd, highlighted: isOn)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .foregroundStyle(isOn ? theme.brand : theme.muted)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isOn ? theme.brandSoft : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func mainPane(theme: EarTheme) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(sectionTitle(for: selectedTab))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.foreground)
                Spacer()
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.muted)
                            .frame(width: 28, height: 28)
                            .background(theme.well, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "action.dismiss"))
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 48)
            .background(theme.ground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.line).frame(height: 1)
            }

            Group {
                switch selectedTab {
                case .general:
                    GeneralSettingsPane(settings: settings, paths: paths)
                case .mirror:
                    MirrorSettingsTab(settings: settings, mirrorService: mirrorService)
                case .system:
                    SystemSettingsPane(
                        settings: settings,
                        diagnosticsService: diagnosticsService,
                        updaterController: updaterController,
                        appVersionLabel: appVersionLabel
                    )
                case .shortcuts:
                    ShortcutsSettingsTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.ground)
    }

    private func sectionTitle(for tab: SettingsTab) -> String {
        switch tab {
        case .general: return String(localized: "settings.nav.general")
        case .mirror: return "\(String(localized: "settings.nav.mirror")) · Ear Mirror"
        case .system: return String(localized: "settings.nav.system")
        case .shortcuts: return String(localized: "settings.nav.shortcuts")
        }
    }

    private var appShortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    private var appVersionLabel: String {
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(appShortVersion) (\(buildNumber))"
    }
}
