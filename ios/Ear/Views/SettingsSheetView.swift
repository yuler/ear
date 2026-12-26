import SwiftUI

struct SettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    @Bindable var engine: MirrorEngine
    let onPairNew: () -> Void
    let onToast: (String) -> Void

    @State private var clearConfirmPresented = false

    private var copy: AppCopy { AppCopy(engine.settings.language) }
    private var theme: EarTheme { EarTheme(colorScheme: colorScheme) }

    private var canClearDownloads: Bool {
        engine.storageSummary.readyCount > 0 || !engine.activeVideoIds.isEmpty
    }

    var body: some View {
        let summary = engine.storageSummary
        let availableText = engine.availableDeviceBytes.map { formatBytes($0) }
        let barRatio: Double = {
            let used = Double(max(0, summary.totalBytes))
            guard used > 0 else { return 0 }
            let denom: Double
            if let avail = engine.availableDeviceBytes, avail > 0 {
                denom = max(used + Double(avail), 4.0 * 1024 * 1024 * 1024)
            } else {
                denom = 4.0 * 1024 * 1024 * 1024
            }
            return min(1, max(0.02, used / denom))
        }()

        NavigationStack {
            Form {
                Section(copy.generalSection) {
                    HStack(spacing: 12) {
                        settingsLabel(copy.appearanceLabel, icon: "sun.max.fill", color: .indigo)
                        Spacer(minLength: 8)
                        appearanceControl
                    }

                    HStack(spacing: 12) {
                        settingsLabel(copy.languageLabel, icon: "globe", color: theme.brand)
                        Spacer(minLength: 8)
                        languageControl
                    }
                }

                Section {
                    Toggle(isOn: Binding(
                        get: { engine.settings.backgroundSync },
                        set: { engine.updateBackgroundSync($0) }
                    )) {
                        settingsLabel(copy.backgroundSyncLabel, icon: "arrow.triangle.2.circlepath", color: .green)
                    }
                } header: {
                    Text(copy.syncSection)
                } footer: {
                    Text(copy.backgroundSyncFooter)
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(copy.downloadedVideosCount(summary.readyCount))
                                .font(.body)
                            Spacer()
                            Text(formatBytes(summary.totalBytes))
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(theme.well)
                                if barRatio > 0 {
                                    Capsule()
                                        .fill(theme.brand)
                                        .frame(width: geo.size.width * barRatio)
                                }
                            }
                        }
                        .frame(height: 8)

                        HStack {
                            HStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(theme.brand)
                                    .frame(width: 8, height: 8)
                                Text("Ear \(formatBytes(summary.totalBytes))")
                            }
                            Spacer()
                            if let availableText {
                                Text(copy.storageAvailableLabel(availableText))
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    }
                    .padding(.vertical, 4)

                    HStack {
                        settingsLabel(copy.storageLocationLabel, icon: "folder.fill", color: .gray)
                        Spacer(minLength: 8)
                        Text(copy.storageLocationPath)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Button {
                        openInFiles()
                    } label: {
                        HStack {
                            settingsLabel(copy.openInFilesLabel, icon: "folder.fill", color: theme.brand)
                                .foregroundStyle(theme.brand)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    Button(role: .destructive) {
                        clearConfirmPresented = true
                    } label: {
                        settingsLabel(copy.clearAllDownloadsLabel, icon: "trash.fill", color: .red)
                            .foregroundStyle(canClearDownloads ? Color.red : Color.red.opacity(0.4))
                    }
                    .disabled(!canClearDownloads)
                } header: {
                    Text(copy.offlineStorageSection)
                } footer: {
                    Text(copy.offlineStorageFooter)
                }

                if let group = engine.group {
                    GroupSettingsSectionView(
                        engine: engine,
                        group: group,
                        theme: theme,
                        copy: copy,
                        onPairNew: onPairNew,
                        onToast: onToast
                    )
                } else {
                    Section {
                        ForEach(engine.macs) { mac in
                            let online = engine.onlineMacIds.contains(mac.id)
                            let counts = engine.macSyncCounts(for: mac.id)
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(online ? Color.green : Color.secondary.opacity(0.4))
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mac.name)
                                        .font(.subheadline.weight(.medium))
                                    Text("\(online ? copy.onlineBadge : copy.offlineBadge) · \(mac.host):\(mac.port) · \(counts.done)/\(counts.total)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                Spacer(minLength: 8)
                                Button(copy.disconnectMac, role: .destructive) {
                                    Task { await engine.unpairMac(id: mac.id) }
                                }
                                .buttonStyle(.bordered)
                                .tint(.red)
                                .controlSize(.small)
                            }
                        }

                        Button {
                            onPairNew()
                        } label: {
                            Label(engine.macs.isEmpty ? copy.groupJoinNew : copy.pairNewMac, systemImage: "plus")
                                .foregroundStyle(theme.brand)
                        }
                    } header: {
                        Text(engine.macs.isEmpty ? copy.groupSection : copy.pairedMacsSection)
                    } footer: {
                        Text(engine.macs.isEmpty ? copy.groupMembersFooter : copy.pairedMacsFooter)
                    }
                }
            }
            .navigationTitle(copy.settingsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.done) { dismiss() }
                }
            }
            .alert(copy.clearAllAlertTitle, isPresented: $clearConfirmPresented) {
                Button(copy.cancel, role: .cancel) {}
                Button(copy.clearAction, role: .destructive) {
                    Task {
                        let result = await engine.clearAllDownloads()
                        onToast(copy.toastClearedAll(formatBytes(result.freedBytes)))
                    }
                }
            } message: {
                Text(copy.clearAllAlertMessage(count: summary.readyCount, sizeText: formatBytes(summary.totalBytes)))
            }
            .task {
                await engine.refreshAvailableDeviceBytes()
            }
        }
    }

    private var appearanceControl: some View {
        let binding = Binding(
            get: { engine.settings.appearance },
            set: { engine.updateAppearance($0) }
        )
        return HStack(spacing: 2) {
            appearanceButton(.system, icon: "circle.lefthalf.filled", binding: binding)
            appearanceButton(.light, icon: "sun.max", binding: binding)
            appearanceButton(.dark, icon: "moon.fill", binding: binding)
        }
        .padding(2)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func appearanceButton(
        _ value: AppAppearance,
        icon: String,
        binding: Binding<AppAppearance>
    ) -> some View {
        let active = binding.wrappedValue == value
        return Button {
            binding.wrappedValue = value
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? theme.brand : .secondary)
                .frame(width: 32, height: 28)
                .background(
                    active ? (theme.isDark ? Color(white: 0.24) : theme.card) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .shadow(color: active ? .black.opacity(0.08) : .clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copy.appearanceName(value))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var languageControl: some View {
        let binding = Binding(
            get: { engine.settings.language },
            set: { engine.updateLanguage($0) }
        )
        return HStack(spacing: 2) {
            languageButton(.zh, flag: "🇨🇳", short: "中", binding: binding)
            languageButton(.en, flag: "🇺🇸", short: "EN", binding: binding)
        }
        .padding(2)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func languageButton(
        _ value: AppLanguage,
        flag: String,
        short: String,
        binding: Binding<AppLanguage>
    ) -> some View {
        let active = binding.wrappedValue == value
        return Button {
            binding.wrappedValue = value
        } label: {
            HStack(spacing: 3) {
                Text(flag)
                    .font(.system(size: 12))
                Text(short)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(active ? theme.brand : .secondary)
            .frame(minWidth: 44, minHeight: 28)
            .padding(.horizontal, 6)
            .background(
                active ? (theme.isDark ? Color(white: 0.24) : theme.card) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .shadow(color: active ? .black.opacity(0.08) : .clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.displayName)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func settingsLabel(_ title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(color)
                .frame(width: 28, height: 28)
                .overlay {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
            Text(title)
        }
    }

    private func openInFiles() {
        guard let url = engine.filesAppURL else {
            onToast(copy.toastFilesUnavailable)
            return
        }
        openURL(url) { accepted in
            if !accepted {
                onToast(copy.toastFilesUnavailable)
            }
        }
    }
}
