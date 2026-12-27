import SwiftUI

struct LibraryHomeTopSectionView: View {
    let engine: MirrorEngine
    let syncingItems: [MirrorItemView]
    let hasOfflinePending: Bool
    let metrics: HomeLayoutMetrics
    let availableWidth: CGFloat
    let theme: EarTheme
    let copy: AppCopy
    let onResume: (MirrorItemView, CGRect?) -> Void
    let onContinueHandoff: (NowPlayingPresence) -> Void
    let onOpenRemote: (String?) -> Void
    let onTapSyncing: (MirrorItemView) -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        let candidate = engine.continueLearningCandidate
        let hasSyncing = !syncingItems.isEmpty

        if let group = engine.group {
            GroupStatusStripView(
                engine: engine,
                group: group,
                theme: theme,
                copy: copy,
                onTap: onOpenSettings,
                onOpenRemote: { onOpenRemote(nil) }
            )
        }

        if !engine.remoteActiveSessions.isEmpty {
            HandoffBannerView(
                sessions: engine.remoteActiveSessions,
                isVideoReadyLocally: { engine.isVideoReadyLocally($0) },
                theme: theme,
                copy: copy,
                onContinue: onContinueHandoff,
                onOpenRemote: { deviceId in onOpenRemote(deviceId) }
            )
        }

        if let candidate,
           hasSyncing,
           let heroRatio = metrics.bentoHeroRatio,
           let bentoHeight = metrics.bentoHeight,
           availableWidth > 0 {
            let gap = metrics.bentoSpacing
            let heroWidth = floor((availableWidth - gap) * heroRatio)

            HStack(alignment: .top, spacing: gap) {
                ContinueLearningHeroView(
                    item: candidate.item,
                    progress: candidate.progress,
                    engine: engine,
                    style: metrics.heroStyle,
                    theme: theme,
                    copy: copy,
                    onResume: { frame in onResume(candidate.item, frame) }
                )
                .frame(width: heroWidth)

                SyncingSectionView(
                    items: syncingItems,
                    engine: engine,
                    columns: 1,
                    bentoHeight: bentoHeight,
                    theme: theme,
                    copy: copy,
                    onTapItem: onTapSyncing
                )
                .frame(maxWidth: .infinity)
            }
        } else {
            if let candidate {
                ContinueLearningHeroView(
                    item: candidate.item,
                    progress: candidate.progress,
                    engine: engine,
                    style: metrics.heroStyle,
                    theme: theme,
                    copy: copy,
                    onResume: { frame in onResume(candidate.item, frame) }
                )
                .frame(maxWidth: metrics.soloHeroMaxWidth ?? .infinity, alignment: .leading)
            }

            if hasSyncing {
                SyncingSectionView(
                    items: syncingItems,
                    engine: engine,
                    columns: metrics.stackedSyncColumns,
                    bentoHeight: nil,
                    theme: theme,
                    copy: copy,
                    onTapItem: onTapSyncing
                )
            } else if engine.pausedInBackground {
                noticeChip(icon: "pause.circle.fill", color: theme.amber, text: copy.bannerPausedBg)
            } else if hasOfflinePending {
                noticeChip(icon: "wifi.exclamationmark", color: theme.amber, text: copy.bannerOfflinePending)
            }
        }
    }

    private func noticeChip(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct LibraryHeaderMinYPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct ConditionalLibrarySearchModifier: ViewModifier {
    let enabled: Bool
    @Binding var text: String
    @Binding var isPresented: Bool
    let prompt: String

    func body(content: Content) -> some View {
        if enabled {
            content
                .searchable(text: $text, isPresented: $isPresented, prompt: prompt)
        } else {
            content
        }
    }
}

struct LibraryToolbarContent: ToolbarContent {
    let selectionMode: Bool
    let isUnpairedEmpty: Bool
    let hasLibraryItems: Bool
    let allLibrarySelected: Bool
    let hasSelectedItems: Bool
    let copy: AppCopy
    let onToggleSelectAll: () -> Void
    let onRequestBatchDelete: () -> Void
    let onExitSelectionMode: () -> Void
    let onOpenScanner: () -> Void
    let onEnterSelectionMode: () -> Void
    let onOpenSettings: () -> Void

    var body: some ToolbarContent {
        if selectionMode {
            ToolbarItem(placement: .topBarLeading) {
                Button(allLibrarySelected ? copy.deselectAll : copy.selectAll, action: onToggleSelectAll)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if hasSelectedItems {
                    Button(role: .destructive, action: onRequestBatchDelete) {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel(copy.delete)
                }
                Button(copy.done, action: onExitSelectionMode)
            }
        } else {
            if !isUnpairedEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenScanner) {
                        Image(systemName: "qrcode.viewfinder")
                    }
                    .accessibilityLabel(copy.scanToPair)
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if !isUnpairedEmpty && hasLibraryItems {
                    Button(action: onEnterSelectionMode) {
                        Image(systemName: "checklist")
                    }
                    .accessibilityLabel(copy.batchSelectLabel)
                }

                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(copy.settingsTitle)
            }
        }
    }
}
